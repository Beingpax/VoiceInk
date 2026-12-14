#!/usr/bin/env python3
"""Check an installed Codex CLI without logging in, sending live prompts, or widening the allowlist."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import shutil
import signal
import json
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
policy = root / "VoiceInk/Infrastructure/Providers/Enhancement/Codex/CodexToolPolicy.swift"
pinned = re.search(r'static let version = "([^"]+)"', policy.read_text()).group(1)
required = {
    "ThreadStartParams": "ephemeral environments allowProviderModelFallback approvalPolicy sandbox baseInstructions model serviceTier",
    "ThreadStartResponse": "thread model modelProvider approvalPolicy sandbox instructionSources",
    "TurnStartParams": "threadId effort input serviceTier",
    "TurnStartResponse": "turn",
    "TurnCompletedNotification": "threadId turn",
    "ItemCompletedNotification": "threadId turnId item",
    "TurnInterruptParams": "threadId turnId",
    "ThreadUnsubscribeParams": "threadId",
}


def run(*args):
    return subprocess.check_output(["codex", *args], text=True, stdin=subprocess.DEVNULL, timeout=30)


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        if self.path == "/v1/responses":
            self.connection.settimeout(3)
            body = self.rfile.read(int(self.headers["Content-Length"]))
            self.server.payload = json.loads(body)
        self.send_error(400, "Synthetic request captured")


def check_tools(directory):
    main = directory / "main.swift"
    main.write_text("""
import Foundation
typealias CodexMessage = [String: Any]
enum CodexError: Error { case incompatible }
let catalog = URL(fileURLWithPath: "catalog.json")
try CodexToolPolicy.restrict(FileHandle.standardInput.readDataToEndOfFile()).write(to: catalog)
let arguments = try CodexToolPolicy.arguments(catalog: catalog)
FileHandle.standardOutput.write(try JSONEncoder().encode(arguments))
""")
    subprocess.run(["swiftc", policy, main, "-o", directory / "policy"], check=True, timeout=60)
    env = {"HOME": str(directory), "CODEX_HOME": str(directory), "PATH": "/usr/bin:/bin",
           "HTTPS_PROXY": "http://127.0.0.1:1", "NO_PROXY": "127.0.0.1"}
    cli = shutil.which("codex")
    catalog = subprocess.check_output([cli, "debug", "models"], env=env, cwd=directory, timeout=20)
    model = json.loads(catalog)["models"][0]["slug"]
    flags = json.loads(subprocess.check_output([directory / "policy"], cwd=directory, input=catalog, timeout=10))
    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.timeout = 10
        flags += ["-c", 'model_provider="fixture"', "-c", 'model_providers.fixture.name="Fixture"',
                  "-c", f'model_providers.fixture.base_url="http://127.0.0.1:{server.server_port}/v1"',
                  "-c", 'model_providers.fixture.wire_api="responses"']
        with subprocess.Popen([cli, "app-server", "--stdio", *flags], cwd=directory, env=env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as process:
            def rpc(identifier, method, params):
                message = {"method": method, "params": params}
                if identifier:
                    message["id"] = identifier
                print(json.dumps(message), file=process.stdin, flush=True)
                if identifier:
                    for line in process.stdout:
                        response = json.loads(line)
                        if response.get("id") == identifier:
                            return response["result"]
                    raise RuntimeError(f"Disconnected during {method}")

            def timeout(*_):
                raise TimeoutError("Codex fixture timed out")

            signal.signal(signal.SIGALRM, timeout)
            signal.alarm(25)
            try:
                rpc(1, "initialize", {"clientInfo": {"name": "voiceink", "version": "1"},
                                      "capabilities": {"experimentalApi": True}})
                rpc(None, "initialized", {})
                thread = rpc(2, "thread/start", {"model": model, "ephemeral": True, "environments": [],
                             "allowProviderModelFallback": False, "approvalPolicy": "never",
                             "sandbox": "read-only", "baseInstructions": "Return only the text."})
                if thread["modelProvider"] != "fixture":
                    raise RuntimeError("Unexpected provider")
                rpc(3, "turn/start", {"threadId": thread["thread"]["id"],
                                      "input": [{"type": "text", "text": "Synthetic example"}]})
                server.handle_request()
                payload = getattr(server, "payload", {})
                # Some models advertise additional_tools inside input instead of top-level tools.
                items = payload.get("input", [])
                if (payload.get("tools", []) != [] or payload.get("model") != model or not items
                        or any(item.get("type") != "message" or "tools" in item for item in items)
                        or "Synthetic example" not in json.dumps(items)):
                    raise RuntimeError("Expected a synthetic request without tools")
            finally:
                signal.alarm(0)
                process.kill()


version = run("--version").strip().split()[-1]
errors = []
with tempfile.TemporaryDirectory() as output:
    run("app-server", "generate-json-schema", "--experimental", "--out", output)
    for name, keys in required.items():
        path = Path(output) / "v2" / (name + ".json")
        properties = json.loads(path.read_text())["properties"] if path.exists() else {}
        missing = set(keys.split()) - properties.keys()
        if missing:
            errors.append(f"{name} missing {sorted(missing)}")
    if not errors:
        check_tools(Path(output))
if version != pinned:
    errors.append(f"Unverified CLI {version}, expected {pinned}. Verify effective tool isolation before upgrading.")
if errors:
    raise SystemExit("\n".join(errors))
print(f"Codex {version} exposes all required fields in {len(required)} protocol schemas and sent no tools to the local fixture.")

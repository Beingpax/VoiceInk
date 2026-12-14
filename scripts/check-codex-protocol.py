#!/usr/bin/env python3
"""Check an installed Codex CLI without logging in, making requests, or widening the allowlist."""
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
if version != pinned:
    errors.append(f"Unverified CLI {version}, expected {pinned}. Verify effective tool isolation before upgrading.")
if errors:
    raise SystemExit("\n".join(errors))
print(f"Codex {version} exposes all required fields in {len(required)} protocol schemas.")

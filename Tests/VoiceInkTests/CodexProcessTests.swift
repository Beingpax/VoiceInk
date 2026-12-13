import Darwin
import Foundation
import XCTest
@testable import VoiceInk

final class CodexProcessTests: XCTestCase {
    func testCatalogRemovesModelSuppliedToolsAndImplicitPriority() throws {
        let catalog = Data("""
            {"models":[{"slug":"fixture","shell_type":"shell_command","apply_patch_tool_type":"freeform",
            "experimental_supported_tools":["clock"],"tool_mode":"code_mode_only","multi_agent_version":"v2",
            "default_service_tier":"priority","supports_search_tool":true,"node_repl_disabled":false}]}
            """.utf8)

        let data = try CodexToolPolicy.restrict(catalog)
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: [CodexMessage]])
        let model = try XCTUnwrap(result["models"]?.first)

        XCTAssertEqual(model["display_name"] as? String, "VoiceInk fixture")
        XCTAssertEqual(model["shell_type"] as? String, "disabled")
        XCTAssertEqual(model["multi_agent_version"] as? String, "disabled")
        XCTAssertTrue(model["apply_patch_tool_type"] is NSNull)
        XCTAssertTrue(model["tool_mode"] is NSNull)
        XCTAssertTrue(model["default_service_tier"] is NSNull)
        XCTAssertEqual(model["experimental_supported_tools"] as? [String], [])
        XCTAssertEqual(model["node_repl_disabled"] as? Bool, true)
        XCTAssertEqual(model["supports_search_tool"] as? Bool, false)
    }

    func testWrapperAndChildShareLoginLockAndExitTogether() throws {
        let files = FileManager.default
        let fixture = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: fixture, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: fixture) }
        let wrapper = fixture.appendingPathComponent("codex")
        let script = #"""
            #!/bin/sh
            set -eu
            if [ "$1" = debug ]; then
              echo '{"models":[{"slug":"fixture"}]}'
              exit
            fi
            test "$CODEX_HOME/auth.lock" -ef "$(dirname "$0")/auth.lock"
            test "$CODEX_HOME/auth.json" -ef "$(dirname "$0")/auth.json"
            /bin/sleep 15 &
            printf '{"child":%s,"home":"%s"}\n' "$!" "$CODEX_HOME"
            wait
            """#
        try script.write(to: wrapper, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapper.path)
        for name in ["auth.lock", "auth.json"] { try Data().write(to: fixture.appendingPathComponent(name)) }
        let process = CodexProcess(executable: wrapper, loginHome: fixture)
        defer { process.close() }
        let deadline = CodexDeadline(seconds: 8)
        try process.send(["method": "initialize"], by: deadline)
        let response = try process.receive(by: deadline)
        let child = try XCTUnwrap(response["child"] as? Int32)
        let home = try XCTUnwrap(response["home"] as? String)
        let leader = process.pid
        XCTAssertEqual(getpgid(child), leader)

        process.close()

        XCTAssertFalse(process.running)
        XCTAssertEqual(kill(leader, 0), -1)
        XCTAssertEqual(kill(child, 0), -1)
        XCTAssertFalse(files.fileExists(atPath: home))
        XCTAssertTrue(files.fileExists(atPath: fixture.appendingPathComponent("auth.lock").path))
    }
}

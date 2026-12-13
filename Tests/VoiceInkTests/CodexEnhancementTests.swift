import Foundation
import XCTest
@testable import VoiceInk

final class CodexEnhancementTests: XCTestCase {
    private let options = CodexOptions(model: "gpt-6-luna")

    func testDuplicateRequiresFreshCodexConsentOnly() {
        var source = ModeConfig(name: "Original", isAIEnhancementEnabled: true, selectedPrompt: "prompt",
                                useScreenCapture: true, selectedAIProvider: "Codex", selectedAIModel: "saved")

        let copy = source.duplicate(named: "Copy")

        XCTAssertNotEqual(copy.id, source.id)
        XCTAssertFalse(copy.isAIEnhancementEnabled)
        XCTAssertNil(copy.selectedAIProvider)
        XCTAssertNil(copy.selectedAIModel)
        XCTAssertEqual(copy.selectedPrompt, source.selectedPrompt)
        XCTAssertTrue(copy.useScreenCapture)
        XCTAssertTrue(source.isAIEnhancementEnabled)
        XCTAssertEqual(source.selectedAIProvider, "Codex")
        XCTAssertEqual(source.selectedAIModel, "saved")

        source.selectedAIProvider = "Local CLI"
        let local = source.duplicate(named: "Local copy")
        XCTAssertTrue(local.isAIEnhancementEnabled)
        XCTAssertEqual(local.selectedAIProvider, source.selectedAIProvider)
        XCTAssertEqual(local.selectedAIModel, source.selectedAIModel)
    }

    @MainActor
    func testStopReleasesPreparedThreadWhenModeChanges() async throws {
        let wire = FakeCodex()
        let pool = CodexPool { wire }
        defer { pool.shutdown() }
        let owner = RecordingTranscriptionPreparation(timing: RecordingTimingTrace(), codexPool: pool)
        let mode = ModeConfig(name: "Codex", isAIEnhancementEnabled: true, selectedAIProvider: "Codex")
        var config: EnhancementRuntimeConfiguration? = EnhancementRuntimeConfiguration(
            mode: mode, isEnabled: true, prompt: CustomPrompt(title: "Test", promptText: "Synthetic"),
            provider: .codex, modelName: options.model, useClipboardContext: false, useSelectedTextContext: false,
            useScreenCaptureContext: false, codexOptions: options
        )
        owner.start(
            resolveModeSnapshot: { _ in DictationModeSnapshot.resolve(mode: mode) { _ in config } },
            resolveConfiguration: { _ in nil }, retireAutoLearn: {}, prepareModel: { _ in }, prepareSession: { _ in nil }
        )
        await fulfillment(of: [wire.prepared], timeout: 2)
        await owner.codexSession?.waitUntilPrepared()
        XCTAssertEqual(owner.codexSession?.recordingID, owner.recordingID)

        config = nil
        owner.freezeModeSelection()
        await fulfillment(of: [wire.unsubscribed], timeout: 2)

        XCTAssertNil(owner.codexSession)
        XCTAssertFalse(wire.methods.contains("turn/start"))
        await owner.finish()
    }

    @MainActor
    func testRawRecordingNeverStartsCodex() async throws {
        let pool = CodexPool { XCTFail("Unexpected launch"); return FakeCodex() }
        let owner = RecordingTranscriptionPreparation(timing: RecordingTimingTrace(), processing: .raw, codexPool: pool)
        let mode = ModeConfig(name: "Codex", isAIEnhancementEnabled: true, selectedAIProvider: "Codex")
        let config = EnhancementRuntimeConfiguration(
            mode: mode, isEnabled: true, prompt: CustomPrompt(title: "Test", promptText: "Synthetic"),
            provider: .codex, modelName: options.model, useClipboardContext: false, useSelectedTextContext: false,
            useScreenCaptureContext: false, codexOptions: options
        )

        owner.start(
            resolveModeSnapshot: { _ in DictationModeSnapshot.resolve(mode: mode) { _ in config } },
            resolveConfiguration: { _ in nil }, retireAutoLearn: {}, prepareModel: { _ in }, prepareSession: { _ in nil }
        )
        _ = try await owner.setup()
        XCTAssertNil(owner.codexSession)
        owner.freezeModeSelection()

        XCTAssertEqual(owner.modeSnapshot?.mode?.id, mode.id)
        XCTAssertNil(owner.codexSession)
        await owner.finish()
    }

    @MainActor
    func testNewModeRequiresExplicitChoiceAndSuccessfulCatalog() {
        let manager = ModeManager.shared
        let previous = (manager.configurations, manager.activeConfiguration)
        defer { (manager.configurations, manager.activeConfiguration) = previous }
        let active = ModeConfig(name: "Existing", isAIEnhancementEnabled: true,
                                selectedAIProvider: "Codex", selectedAIModel: "saved")
        manager.configurations = [active]
        manager.activeConfiguration = active
        let edit = ModeConfigDraft(mode: .edit(active), modeManager: manager)
        var draft = ModeConfigDraft(mode: .add, modeManager: manager)
        draft.applyAddModeDefaults(snapshot: .empty)

        XCTAssertNil(draft.selectedAIProvider)
        XCTAssertNil(draft.selectedAIModel)
        XCTAssertEqual(edit.selectedAIProvider, "Codex")
        XCTAssertEqual(edit.selectedAIModel, "saved")
        draft.selectedAIProvider = "Codex"
        draft.isAIEnhancementEnabled = true
        draft.selectInitialCodexModel(available: [], preferred: options.model)
        XCTAssertNil(draft.selectedAIModel)
        XCTAssertTrue(ModeValidator(modeManager: manager).validateForSave(config: draft.makeConfig(mode: .add), mode: .add)
            .contains { $0.id == "missingEnhancementModel" })
        draft.selectInitialCodexModel(available: ["another"], preferred: options.model)
        XCTAssertEqual(draft.selectedAIModel, "another")
        draft.selectInitialCodexModel(available: [options.model], preferred: options.model)
        XCTAssertEqual(draft.selectedAIModel, "another")
    }

    func testCancellationDuringThreadStartClosesProcess() async {
        let wire = FakeCodex(.pending)
        let pool = CodexPool { wire }
        let session = CodexSession(options: options, pool: pool)
        await fulfillment(of: [wire.prepared], timeout: 2)

        session.cancel()
        await fulfillment(of: [wire.closed], timeout: 2)

        XCTAssertFalse(wire.methods.contains("turn/start"))
        XCTAssertFalse(wire.methods.contains("thread/unsubscribe"))
    }

    func testEmptyPreparationEarlyEventsAndReuse() async throws {
        let wire = FakeCodex()
        let pool = CodexPool { wire }
        defer { pool.shutdown() }
        let first = CodexSession(options: options, pool: pool)
        await fulfillment(of: [wire.prepared], timeout: 2)
        XCTAssertFalse(wire.methods.contains("turn/start"))

        let answer = try await first.enhance(system: "context", user: "transcript", timeout: 2)
        let fast = CodexSession(options: .init(model: options.model, fast: true), pool: pool)
        let second = try await fast.enhance(system: "different", user: "next", timeout: 2)

        XCTAssertEqual(answer, "answer 1")
        XCTAssertEqual(second, "answer 2")
        XCTAssertEqual(wire.methods.filter { $0 == "initialize" }.count, 1)
        XCTAssertEqual(wire.methods.filter { $0 == "thread/unsubscribe" }.count, 2)
        XCTAssertEqual(wire.tiers, ["standard", "standard", "priority", "priority"])
        XCTAssertTrue(wire.prompts[0].contains("context"))
        XCTAssertTrue(wire.prompts[0].contains("transcript"))
        XCTAssertFalse(wire.prompts[1].contains("transcript"))
        XCTAssertNotEqual(first.recordingID, fast.recordingID)
    }

    func testCancelledTurnLeavesConcurrentRecordingAlive() async throws {
        let blocked = FakeCodex(.hang)
        let other = FakeCodex()
        var wires = [blocked, other]
        let pool = CodexPool { wires.removeFirst() }
        defer { pool.shutdown() }
        let session = CodexSession(options: options, pool: pool)
        let call = Task { try await session.enhance(system: "", user: "one", timeout: 5) }
        await fulfillment(of: [blocked.started], timeout: 2)
        let next = CodexSession(options: options, pool: pool)
        await fulfillment(of: [other.prepared], timeout: 2)

        call.cancel()
        do { _ = try await call.value; XCTFail() } catch is CancellationError {}
        let answer = try await next.enhance(system: "", user: "two", timeout: 2)

        XCTAssertEqual(answer, "answer 1")
        XCTAssertTrue(blocked.methods.contains("turn/interrupt"))
        XCTAssertFalse(blocked.running)
        XCTAssertTrue(other.running)
    }

    func testCancelBeforeTurnAndIdleShutdown() async throws {
        let wire = FakeCodex()
        let pool = CodexPool(idleSeconds: 0.02) { wire }
        let session = CodexSession(options: options, pool: pool)
        await fulfillment(of: [wire.prepared], timeout: 2)

        session.cancel()
        await fulfillment(of: [wire.closed], timeout: 2)

        XCTAssertFalse(wire.methods.contains("turn/start"))
        XCTAssertFalse(wire.running)
    }

    func testFailClosedWithoutRetry() async throws {
        for (scenario, expected) in [(FakeCodex.Scenario.hang, CodexError.timeout), (.noLogin, .login),
                                     (.incompatible, .incompatible), (.unrestricted, .isolation),
                                     (.mcp, .isolation), (.tool, .isolation), (.failed, .failed),
                                     (.crash, .disconnected), (.wrongModel, .isolation)] {
            let wire = FakeCodex(scenario)
            let pool = CodexPool { wire }
            let session = CodexSession(options: options, pool: pool)

            do {
                _ = try await session.enhance(system: "", user: "private", timeout: scenario == .hang ? 0.1 : 2)
                XCTFail()
            } catch {
                XCTAssertEqual(error as? CodexError, expected)
                XCTAssertFalse(error.localizedDescription.contains("private"))
            }
            XCTAssertLessThanOrEqual(wire.prompts.count, 1)
            if [.incompatible, .unrestricted, .noLogin, .mcp, .wrongModel].contains(scenario) { XCTAssertTrue(wire.prompts.isEmpty) }
            if scenario == .tool { XCTAssertTrue(wire.refused) }
            pool.shutdown()
        }
    }

    func testCrashBeforeInputStartsFreshThreadOnlyOnce() async throws {
        let dead = FakeCodex()
        let replacement = FakeCodex()
        var wires = [dead, replacement]
        let pool = CodexPool { wires.removeFirst() }
        defer { pool.shutdown() }
        let session = CodexSession(options: options, pool: pool)
        await fulfillment(of: [dead.prepared], timeout: 2)
        dead.running = false

        let answer = try await session.enhance(system: "system", user: "one", timeout: 2)

        XCTAssertEqual(answer, "answer 1")
        XCTAssertTrue(dead.prompts.isEmpty)
        XCTAssertEqual(replacement.prompts.count, 1)
    }

    func testRefreshRetiresOlderLeasesOnlyAfterTheirRecordingsFinish() throws {
        let pool = CodexPool { FakeCodex() }
        defer { pool.shutdown() }
        let first = try pool.acquire()
        let second = try pool.acquire()

        let refreshed = try pool.acquire(refresh: true)
        XCTAssertTrue(first.transport.running)
        pool.release(first, reusable: true)
        XCTAssertFalse(first.transport.running)
        let concurrent = try pool.acquire()
        pool.release(concurrent, reusable: true)
        pool.release(refreshed, reusable: true, refreshed: true)

        let next = try pool.acquire()
        XCTAssertTrue(next === refreshed)
        XCTAssertTrue(second.transport.running)
        pool.release(second, reusable: true)
        XCTAssertFalse(second.transport.running)
        XCTAssertTrue(next.transport.running)
    }

    func testCatalogAndConfiguration() async throws {
        let wire = FakeCodex()
        let pool = CodexPool { wire }
        defer { pool.shutdown() }
        let models = try await pool.catalog()

        XCTAssertEqual(models.map(\.name), ["gpt-6-luna", "another"])
        XCTAssertEqual(models.first?.defaultEffort, "low")
        XCTAssertTrue(models.first?.fast == true)
        XCTAssertFalse(AIProvider.codex.requiresAPIKey)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let values: [String: ConfigurationValue] = [
            "CodexSelectedModel": .string("another"), "CodexReasoningEffort": .string("low"), "CodexFast": .bool(true)
        ]
        try ConfigurationPreferences.apply(values, to: defaults)
        let saved = try ConfigurationPreferences.capture(from: defaults)
        for (key, value) in values { XCTAssertEqual(saved[key], value) }
        XCTAssertNoThrow(try ConfigurationPreferences.validate([
            "CodexSelectedModel": .string("another"), "CodexReasoningEffort": .string("low"), "CodexFast": .bool(true)
        ]))
        XCTAssertThrowsError(try ConfigurationPreferences.validate(["CodexReasoningEffort": .string("unknown")]))
        XCTAssertThrowsError(try ConfigurationPreferences.validate(["CodexFast": .string("true")]))
    }
}

private final class FakeCodex: CodexTransport {
    enum Scenario { case success, pending, incompatible, unrestricted, noLogin, mcp, hang, tool, failed, crash, wrongModel }
    let unsubscribed = XCTestExpectation(description: "thread discarded")
    let prepared = XCTestExpectation(description: "thread ready")
    let started = XCTestExpectation(description: "turn acknowledged")
    let closed = XCTestExpectation(description: "process closed")
    private let scenario: Scenario
    private var replies: [CodexMessage] = []
    private var thread = 0
    var methods: [String] = []
    var tiers: [String] = []
    var prompts: [String] = []
    var running = true
    var refused = false

    init(_ scenario: Scenario = .success) { self.scenario = scenario }

    func close() {
        running = false
        closed.fulfill()
    }

    func receive(by deadline: CodexDeadline) throws -> CodexMessage {
        while replies.isEmpty { try deadline.check(); usleep(1000) }
        let next = replies.removeFirst()
        if replies.isEmpty && methods.last == "turn/start" { started.fulfill() }
        return next
    }

    func send(_ message: CodexMessage, by deadline: CodexDeadline) throws {
        try deadline.check()
        if message["error"] != nil { refused = true; return }
        let method = try XCTUnwrap(message["method"] as? String)
        methods.append(method)
        guard let id = message["id"] else { return }
        let p = try XCTUnwrap(message["params"] as? CodexMessage)
        var result: CodexMessage = [:]
        switch method {
        case "initialize":
            result["userAgent"] = scenario == .incompatible ? "cli/0.0.1 (test)" : "cli/0.177.4 (test)"
        case "account/read":
            if scenario != .noLogin { result["account"] = ["type": "chatgpt"] }
        case "mcpServerStatus/list":
            result = ["data": scenario == .mcp ? ["unexpected"] : [], "nextCursor": NSNull()]
        case "model/list":
            let name = p["cursor"] == nil ? "another" : "gpt-6-luna"
            let row: CodexMessage = ["model": name, "displayName": scenario == .unrestricted ? name : "VoiceInk " + name, "hidden": false, "inputModalities": ["text"],
                                     "supportedReasoningEfforts": [["reasoningEffort": "low"]],
                                     "defaultReasoningEffort": "medium", "serviceTiers": [["id": "priority"]]]
            result["data"] = [row, ["model": "incompatible"]]
            if p["cursor"] == nil { result["nextCursor"] = "page2" }
        case "thread/unsubscribe": unsubscribed.fulfill()
        case "thread/start":
            thread += 1
            XCTAssertNil(p["input"])
            XCTAssertEqual(p["ephemeral"] as? Bool, true)
            XCTAssertEqual(p["sandbox"] as? String, "read-only")
            XCTAssertEqual(p["approvalPolicy"] as? String, "never")
            tiers.append(p["serviceTier"] as? String ?? "standard")
            result = ["thread": ["id": "t\(thread)", "ephemeral": true, "environments": []] as CodexMessage,
                      "model": scenario == .wrongModel ? "other" : "gpt-6-luna", "modelProvider": "openai",
                      "approvalPolicy": "never", "instructionSources": [],
                      "sandbox": ["type": "readOnly", "networkAccess": false] as CodexMessage]
            prepared.fulfill()
            if scenario == .pending { return }
        case "turn/start":
            XCTAssertEqual(p["threadId"] as? String, "t\(thread)")
            XCTAssertEqual(p["effort"] as? String, "low")
            tiers.append(p["serviceTier"] as? String ?? "standard")
            prompts.append(try XCTUnwrap((p["input"] as? [[String: String]])?.first?["text"]))
            if scenario == .crash { throw CodexError.disconnected }
            if scenario == .tool { replies.append(["id": 400, "method": "item/tool/call"]) }
            if scenario != .hang {
                for (tid, turn, phase, text) in [("t\(thread)", "a", "final_answer", " answer \(thread) "),
                                                 ("wrong", "a", "final_answer", "wrong thread"),
                                                 ("t\(thread)", "b", "final_answer", "wrong turn"),
                                                 ("t\(thread)", "a", "commentary", "progress")] {
                    let item = ["type": "agentMessage", "text": text, "phase": phase]
                    let params: CodexMessage = ["threadId": tid, "turnId": turn, "item": item]
                    replies.append(["method": "item/completed", "params": params])
                }
                let turn = ["id": "a", "status": scenario == .failed ? "failed" : "completed"]
                let params: CodexMessage = ["threadId": "t\(thread)", "turn": turn]
                replies.append(["method": "turn/completed", "params": params])
            }
            result["turn"] = ["id": "a"]
        default: break
        }
        replies.append(["id": id, "result": result])
    }
}

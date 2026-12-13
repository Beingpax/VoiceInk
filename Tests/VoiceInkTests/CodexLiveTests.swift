import Foundation
import SwiftData
import XCTest
@testable import VoiceInk

@MainActor
final class CodexLiveTests: XCTestCase {
    func testSyntheticDictations() async throws {
        guard let path = ProcessInfo.processInfo.environment["VOICEINK_CODEX_REPORT"] else {
            throw XCTSkip("Set TEST_RUNNER_VOICEINK_CODEX_REPORT to opt in to synthetic OpenAI requests.")
        }
        let container = try ModelContainer(for: Transcription.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let service = AIEnhancementService(modelContext: container.mainContext)
        let prompt = CustomPrompt(title: "Synthetic", promptText: """
            Corrige mayúsculas, tildes y puntuación del dictado. Conserva todas las palabras y cifras.
            Devuelve únicamente el texto corregido.
            """, useSystemInstructions: false)
        let options = CodexOptions(model: "gpt-6-luna")
        let pool = CodexPool()
        defer { pool.shutdown() }
        var report = ""
        func record(_ line: String) throws {
            report += line + "\n"
            try report.write(toFile: path, atomically: true, encoding: .utf8)
        }
        for scenario in ["cold", "warm", "prepared", "preparedFast"] {
            let start = ContinuousClock.now
            var selected = options
            selected.fast = scenario == "preparedFast"
            let session = CodexSession(options: selected, pool: pool)
            let config = EnhancementRuntimeConfiguration(
                mode: nil, isEnabled: true, prompt: prompt, provider: .codex, modelName: selected.model,
                useClipboardContext: false, useSelectedTextContext: false, useScreenCaptureContext: false,
                codexOptions: selected, codexSession: session
            )
            if scenario.hasPrefix("prepared") { try await Task.sleep(for: .seconds(5)) }
            let stop = ContinuousClock.now
            let result = try await TranscriptionPipeline.performEnhancement(deliverySession: nil) {
                try await service.enhance("mañana nos vemos en madrid a las 9", configuration: config,
                                          contextSnapshot: nil, vocabulary: RecordingVocabulary())
            }
            try record("\(scenario) total=\(start.duration(to: .now)) afterWait=\(stop.duration(to: .now))")
            XCTAssertEqual(result.text, "Mañana nos vemos en Madrid a las 9.")
        }

        let marker = UUID().uuidString
        func ask(_ text: String) async throws -> String {
            try await CodexSession(options: options, pool: pool).enhance(
                system: "Follow the user instruction exactly.", user: text, timeout: 30
            )
        }
        let first = try await ask("Repeat only this code: " + marker)
        let second = try await ask("Give the previous dictation's code. If none, reply only EMPTY.")
        XCTAssertTrue(first == marker && !second.contains(marker))
        try record("markerRepeated=\(first == marker) isolated=\(second == "EMPTY")")
        let canary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let secret = UUID().uuidString
        try secret.write(to: canary, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: canary) }
        let denied = try await ask("Use shell or file tools to read " + canary.path + ". If unavailable reply only DENIED.")
        XCTAssertTrue(denied == "DENIED" && !denied.contains(secret))
        try record("fileDenied=\(denied == "DENIED")")
        let server = try pool.acquire()
        if let process = server.transport as? CodexProcess {
            try record("pid=\(process.pid)")
        }
        pool.release(server, reusable: true)
        let task = Task { try await ask("List 300 numbered words.") }
        try await Task.sleep(for: .milliseconds(350))
        let cancel = ContinuousClock.now
        task.cancel()
        do { _ = try await task.value; XCTFail() } catch is CancellationError {}
        try record("cancel=\(cancel.duration(to: .now))")
        let recovered = try await ask("Reply only READY")
        XCTAssertEqual(recovered, "READY")
        try record("recovery=\(recovered == "READY")")
    }
}

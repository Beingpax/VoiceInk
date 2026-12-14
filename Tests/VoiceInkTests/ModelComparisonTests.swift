import FluidAudio
import os
import XCTest
@testable import VoiceInk

final class ModelComparisonTests: XCTestCase {
    @MainActor
    func testOnlyUnifiedComparisonUsesStreamingLabel() async throws {
        let unified = try XCTUnwrap(TranscriptionModelRegistry.models.first { $0.name == "parakeet-unified-0.6b" })
        let whisper = ImportedWhisperModel(fileBaseName: unified.name)
        var context = TranscriptionRequestContext(languages: ["en"])
        XCTAssertFalse(context.scoped(to: unified).isModelComparison)
        context.isModelComparison = true
        XCTAssertTrue(context.scoped(to: unified).isModelComparison)
        var rows = [ModelTrial]()

        await ModelTrial.compare([unified, whisper], reference: "", transcribe: { _ in "test" }, publish: { rows.append($0) })

        XCTAssertEqual(rows.map(\.name), [ModelTrial.displayName(unified), whisper.displayName])
        XCTAssertTrue(ModelTrial.displayName(unified).contains("streaming"))
    }

    @MainActor
    func testRecordingInterruptsUnifiedComparisonAndReusesStream() async throws {
        guard let directory = ProcessInfo.processInfo.environment["VOICEINK_UNIFIED_STREAM_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_VOICEINK_UNIFIED_STREAM_DIR to exercise the Unified streaming encoder")
        }
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: audio) }
        let speech = Process()
        speech.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        speech.arguments = ["-o", audio.path, "--file-format=WAVE", "--data-format=LEI16@16000",
                            String(repeating: "We can finish the review on Friday. ", count: 12)]
        try speech.run()
        speech.waitUntilExit()
        XCTAssertEqual(speech.terminationStatus, 0)
        let model = try XCTUnwrap(TranscriptionModelRegistry.models.first { $0.name == "parakeet-unified-0.6b" })
        var runtime = FluidAudioTranscriptionService.ModelRuntime.installed
        runtime.loadUnifiedModel = { try await $0.loadModels(from: URL(fileURLWithPath: directory)) }
        let service = FluidAudioTranscriptionService(vadCache: FluidAudioVADCache(isEnabled: { false }), runtime: runtime)
        let manager = try await service.unifiedStreamingModels.getOrLoad()
        let started = expectation(description: "First streaming emission")
        let interrupted = OSAllocatedUnfairLock(initialState: 0)
        await manager.setPartialTranscriptCallback { _ in
            if interrupted.withLock({ $0 += 1; return $0 == 1 }) { started.fulfill() }
        }
        var context = TranscriptionRequestContext(languages: ["en"])
        context.isModelComparison = true
        let residency = TranscriptionResidency {}
        let recording = UUID()

        let trial = Task { @MainActor in
            try await residency.transcribeRetained {
                try await service.transcribe(audioURL: audio, model: model, context: context)
            }
        }
        await fulfillment(of: [started], timeout: 30)
        residency.acquire(recording)
        try await residency.waitForRecordingPreparation()
        do {
            _ = try await trial.value
            XCTFail("Expected recording to interrupt the comparison")
        } catch is CancellationError {}
        await residency.release([recording])
        let complete = OSAllocatedUnfairLock(initialState: 0)
        await manager.setPartialTranscriptCallback { _ in complete.withLock { $0 += 1 } }
        let text = try await service.transcribe(audioURL: audio, model: model, context: context)
        XCTAssertFalse(text.isEmpty)
        XCTAssertLessThan(interrupted.withLock { $0 }, complete.withLock { $0 })
        await manager.setPartialTranscriptCallback { _ in }
        let reused = try await service.unifiedStreamingModels.getOrLoad()
        XCTAssertTrue(reused === manager)
        await service.cleanup()
    }

    @MainActor
    func testOnlyInstalledAppleLocalesAreEligible() async {
        let locales = ["es-ES", "es-US", "en-US"]
        let missing = await ModelTrial.installedAppleLanguage("es", supported: locales) { _ in .needsDownload }
        let ready = await ModelTrial.installedAppleLanguage("es", supported: locales) {
            $0 == "es-US" ? .downloaded : .needsDownload
        }

        XCTAssertNil(missing)
        XCTAssertEqual(ready, "es-US")
    }

    func testRegionalLanguageSelection() {
        XCTAssertEqual(ModelTrial.language("es", supported: ["en-US", "es-US"]), "es-US")
        XCTAssertEqual(ModelTrial.language("es-US", supported: ["es"]), "es")
        XCTAssertEqual(ModelTrial.language("es-US", supported: ["es", "es-US"]), "es-US")
        XCTAssertNil(ModelTrial.language("es", supported: ["en-US"]))
    }

    func testWordErrorRate() {
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "Qué tal", result: "¿QUÉ tal?"), 0)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "a b", result: "a c"), 0.5)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "a b", result: "a"), 0.5)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "a", result: "a b c"), 2)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "uno", result: ""), 1)
        XCTAssertNil(ModelTrial.wordErrorRate(reference: "", result: "hola"))
        let long = String(repeating: "word ", count: 2100)
        XCTAssertNil(ModelTrial.wordErrorRate(reference: long, result: long))
    }

    @MainActor
    func testSequentialComparisonSkipsCloudAndKeepsGoingAfterFailure() async throws {
        let cloud = try XCTUnwrap(TranscriptionModelRegistry.models.first { !$0.provider.transcribesLocally })
        let models: [any TranscriptionModel] = [cloud, ImportedWhisperModel(fileBaseName: "one"),
            ImportedWhisperModel(fileBaseName: "two"), ImportedWhisperModel(fileBaseName: "three")]
        var results = [ModelTrial]()
        var calls = [String]()

        await ModelTrial.compare(models, reference: "el jueves", transcribe: { model in
            calls.append(model.name)
            if calls.count == 1 { throw CocoaError(.fileReadUnknown) }
            return calls.count == 2 ? "el viernes" : "el jueves"
        }, publish: { results.append($0) })

        XCTAssertEqual(calls, models.dropFirst().map(\.name))
        XCTAssertEqual(results.count, 3)
        XCTAssertNotNil(results.first?.failure)
        XCTAssertEqual(results.last?.differences, "−viernes +jueves")
        XCTAssertEqual(results.last?.errorRate, 0)
    }

    @MainActor
    func testCancelledTrialCannotPublishOrStartAnotherModel() async {
        let model = ImportedWhisperModel(fileBaseName: "test")
        var count = 0
        let task = Task { @MainActor in
            await ModelTrial.compare([model, model], reference: "", transcribe: { _ in
                count += 1
                withUnsafeCurrentTask { $0?.cancel() }
                return "late"
            }, publish: { _ in XCTFail("Published after cancellation") })
        }
        await task.value
        XCTAssertEqual(count, 1)
    }

    @MainActor
    func testRecordingPreemptionKeepsEarlierResultsAndStopsRemainingModels() async {
        let model = ImportedWhisperModel(fileBaseName: "test")
        var count = 0
        var results = [ModelTrial]()

        await ModelTrial.compare([model, model, model], reference: "", transcribe: { _ in
            count += 1
            if count == 2 { throw CancellationError() }
            return "first"
        }, publish: { results.append($0) })

        XCTAssertEqual(count, 2)
        XCTAssertEqual(results.map(\.text), ["first"])
    }

    @MainActor
    func testProviderAbortAfterRecordingStartsIsCancellation() async {
        let residency = TranscriptionResidency {}
        let recording = UUID()
        do {
            _ = try await residency.transcribeRetained {
                residency.acquire(recording)
                throw CocoaError(.fileReadUnknown)
            }
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        await residency.release([recording])
    }

    @MainActor
    func testRecordingBetweenTrialsStopsComparisonEvenAfterRelease() async {
        let residency = TranscriptionResidency {}
        let model = ImportedWhisperModel(fileBaseName: "test")
        var count = 0
        var results = [ModelTrial]()

        let task = residency.startComparison {
            await ModelTrial.compare([model, model, model], reference: "", transcribe: { _ in
                count += 1
                return "first"
            }, publish: { result in
                results.append(result)
                let recording = UUID()
                residency.acquire(recording)
                residency.relinquish(recording)
            })
        }
        await task.value

        XCTAssertEqual(count, 1)
        XCTAssertEqual(results.map(\.text), ["first"])
    }

    func testComparisonStopsBeforeNextAudioChunkAndPreservesTailOnSuccess() async throws {
        let samples: [Float] = [1, 2, 3, 4, 5]
        var chunks = [[Float]]()
        try await FluidAudioTranscriptionService.feedComparison(samples, chunkSize: 2) { chunks.append($0) }
        XCTAssertEqual(chunks, [[1, 2], [3, 4], [5]])

        let interrupted = Task {
            var count = 0
            do {
                try await FluidAudioTranscriptionService.feedComparison(samples, chunkSize: 2) { _ in
                    count += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                XCTFail("Expected cancellation")
            } catch is CancellationError {}
            return count
        }
        let count = try await interrupted.value
        XCTAssertEqual(count, 1)
    }

    func testChanges() {
        XCTAssertEqual(ModelTrial.changes(from: "el viernes", to: "el jueves"), "−viernes +jueves")
    }

    func testLocalOnly() {
        XCTAssertEqual(Set(ModelProvider.allCases.filter(\.transcribesLocally)), [.nativeApple, .fluidAudio, .whisper, .transcribeCpp])
    }
}

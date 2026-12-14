import XCTest
@testable import VoiceInk

final class ModelComparisonTests: XCTestCase {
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

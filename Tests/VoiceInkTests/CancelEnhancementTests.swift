import Foundation
import SwiftData
import Testing
@testable import VoiceInk

@MainActor
struct CancelEnhancementTests {
    @Test func cancelingARecordingStopsItsRequest() async throws {
        let recording = try CanceledRecording()
        let run = Task { await recording.run() }
        try await recording.service.waitUntilRequested()

        recording.isCanceled = true
        recording.pipeline.cancelEnhancement()
        await run.value

        #expect(recording.service.wasStopped)
        #expect(recording.transcription.transcriptionStatus == TranscriptionStatus.canceled.rawValue)
        #expect(recording.transcription.enhancedText == nil)
    }

    @Test func cancelingTheTaskOfThePipelineStopsTheRequestToo() async throws {
        let recording = try CanceledRecording()
        let run = Task { await recording.run() }
        try await recording.service.waitUntilRequested()

        recording.isCanceled = true
        run.cancel()
        await run.value

        #expect(recording.service.wasStopped)
        #expect(recording.transcription.transcriptionStatus == TranscriptionStatus.canceled.rawValue)
    }
}

/// A recording whose text is being enhanced by a model that takes five seconds. Every test cancels it, so nothing is delivered.
@MainActor
private final class CanceledRecording {
    let service: SlowEnhancementService
    let pipeline: TranscriptionPipeline
    let transcription = Transcription(text: "", duration: 0, transcriptionStatus: .pending)
    var isCanceled = false

    private let container: ModelContainer
    private let models: WhisperModelManager
    private let mode = ModeConfig(name: "Test", isAIEnhancementEnabled: true)

    init() throws {
        // The same three stores as in the app.
        let transcripts = Schema([Transcription.self])
        let dictionary = Schema([VocabularyWord.self, WordReplacement.self])
        let stats = Schema([SessionMetric.self, RecordingOutcome.self])
        container = try ModelContainer(
            for: Schema([
                Transcription.self, VocabularyWord.self, WordReplacement.self, SessionMetric.self, RecordingOutcome.self,
            ]),
            configurations: ModelConfiguration("default", schema: transcripts, isStoredInMemoryOnly: true),
            ModelConfiguration("dictionary", schema: dictionary, isStoredInMemoryOnly: true),
            ModelConfiguration("stats", schema: stats, isStoredInMemoryOnly: true)
        )
        let directory = FileManager.default.temporaryDirectory
        models = WhisperModelManager(modelsDirectory: directory)
        service = SlowEnhancementService(modelContext: container.mainContext)
        pipeline = TranscriptionPipeline(
            modelContext: container.mainContext,
            serviceRegistry: TranscriptionServiceRegistry(
                modelProvider: models, modelsDirectory: directory, modelContext: container.mainContext),
            enhancementService: service
        )
        container.mainContext.insert(transcription)
    }

    func run() async {
        let model = CustomCloudModel(
            name: "test", displayName: "Test", description: "", apiEndpoint: "http://127.0.0.1", modelName: "test")
        await pipeline.run(
            transcription: transcription,
            audioURL: FileManager.default.temporaryDirectory.appendingPathComponent("missing.wav"),
            transcriptionConfiguration: TranscriptionRuntimeConfiguration(
                mode: mode, model: model, language: "en", isRealtimeEnabled: false),
            formattingConfiguration: { .init(mode: self.mode, isTextFormattingEnabled: false) },
            session: FixedTranscript(),
            enhancementConfiguration: {
                .init(mode: self.mode, isEnabled: true, prompt: nil, provider: .custom, modelName: "test")
            },
            vocabularyPreparation: RecordingVocabularyPreparation(savedVocabulary: RecordingVocabulary()),
            outputConfiguration: {
                .init(mode: self.mode, outputMode: .customCommand, autoSendKey: .none, customCommand: nil)
            },
            onStateChange: { _ in },
            shouldCancel: { self.isCanceled },
            onCancel: {},
            onDismiss: {}
        )
    }
}

private final class SlowEnhancementService: AIEnhancementService {
    private(set) var wasStopped = false
    private var wasRequested = false

    init(modelContext: ModelContext) {
        super.init(aiService: AIService(), modelContext: modelContext)
    }

    override func isConfigured(for configuration: EnhancementRuntimeConfiguration) -> Bool { true }

    override func enhance(
        _ text: String,
        configuration: EnhancementRuntimeConfiguration,
        contextSnapshot: RecordingContextSnapshot? = nil,
        vocabulary: RecordingVocabulary? = nil
    ) async throws -> AIEnhancementResult {
        wasRequested = true
        do {
            try await Task.sleep(for: .seconds(5))
        } catch {
            wasStopped = true
            throw error
        }
        return AIEnhancementResult(text: "Enhanced", duration: 5, promptName: nil, systemMessage: nil, userMessage: nil)
    }

    func waitUntilRequested() async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !wasRequested {
            try #require(ContinuousClock.now < deadline, "The text never reached the enhancement")
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

@MainActor
private final class FixedTranscript: TranscriptionSession {
    func prepare(
        configuration: TranscriptionRuntimeConfiguration, vocabulary: RecordingVocabulary
    ) async throws -> ((Data) -> Void)? { nil }

    func transcribe(audioURL: URL, vocabulary: RecordingVocabulary) async throws -> String {
        // Longer than 15 words, the highest limit of "Skip short transcriptions", which the tests read from the app's settings.
        "a transcript of more than fifteen words, so that it is enhanced with any setting for skipping short transcriptions on this Mac"
    }

    func cancel() {}
}

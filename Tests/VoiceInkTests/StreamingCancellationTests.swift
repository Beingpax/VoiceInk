import Foundation
import Testing
@testable import VoiceInk

@MainActor
struct StreamingCancellationTests {
    @Test(arguments: [false, true])
    func waitsForProviderDisconnect(cancelFirst: Bool) async throws {
        let model = try #require(TranscriptionModelRegistry.models.first)
        let provider = TestProvider()
        let service = TestStreamingService(provider: provider)
        try await service.startStreaming(model: model, context: .currentDefaults)

        if cancelFirst {
            service.cancel()
        }
        await service.cancelAndWait()

        #expect(!service.isActive)
        #expect(provider.completedDisconnects == 1)
    }

    @Test func waitsForDisconnectBeforeBatchFallbackWhenConnectIsPending() async throws {
        let model = try #require(TranscriptionModelRegistry.models.first { $0.provider == .soniox })
        let provider = TestProvider(suspendConnection: true)
        let service = TestStreamingService(provider: provider)
        let session = StreamingTranscriptionSession(
            streamingService: service,
            fallbackService: TestFallbackService(provider: provider)
        )
        let configuration = TranscriptionRuntimeConfiguration(
            mode: ModeConfig(name: "Test", isAIEnhancementEnabled: false),
            model: model,
            language: "en",
            isRealtimeEnabled: true
        )
        let vocabulary = RecordingVocabulary()
        _ = try await session.prepare(configuration: configuration, vocabulary: vocabulary)
        var connectionStarted = provider.connectionStarted.stream.makeAsyncIterator()
        try #require(await connectionStarted.next() != nil)

        let text = try await session.transcribe(
            audioURL: URL(fileURLWithPath: "test.wav"),
            vocabulary: vocabulary
        )

        #expect(text == "Batch transcript")
    }
}

private final class TestStreamingService: StreamingTranscriptionService {
    private let testProvider: TestProvider

    init(provider: TestProvider) {
        testProvider = provider
        super.init()
    }

    override func createProvider(
        for model: any TranscriptionModel, vocabulary: RecordingVocabulary
    ) -> StreamingTranscriptionProvider {
        testProvider
    }
}

private final class TestProvider: StreamingTranscriptionProvider {
    let transcriptionEvents = AsyncStream<StreamingTranscriptionEvent> { $0.finish() }
    let connectionStarted = AsyncStream<Void>.makeStream()
    private let connectionHold = AsyncStream<Void>.makeStream()
    private let suspendConnection: Bool
    @MainActor private(set) var completedDisconnects = 0
    @MainActor private(set) var connectionWasCancelled = false

    init(suspendConnection: Bool = false) {
        self.suspendConnection = suspendConnection
    }

    @MainActor
    func connect(model: any TranscriptionModel, language: String?) async throws {
        guard suspendConnection else { return }
        connectionStarted.continuation.yield()
        var hold = connectionHold.stream.makeAsyncIterator()
        _ = await hold.next()
        connectionWasCancelled = Task.isCancelled
    }

    func sendAudioChunk(_ data: Data) async throws {}
    func commit() async throws {}

    func disconnect() async {
        await Task.yield()
        await MainActor.run { completedDisconnects += 1 }
    }
}

private struct TestFallbackService: TranscriptionService {
    let provider: TestProvider

    @MainActor
    func transcribe(audioURL: URL, model: any TranscriptionModel, context: TranscriptionRequestContext) async throws
        -> String
    {
        #expect(provider.connectionWasCancelled)
        #expect(provider.completedDisconnects == 1)
        return "Batch transcript"
    }
}

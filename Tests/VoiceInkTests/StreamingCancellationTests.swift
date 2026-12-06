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
    @MainActor private(set) var completedDisconnects = 0

    func connect(model: any TranscriptionModel, language: String?) async throws {}
    func sendAudioChunk(_ data: Data) async throws {}
    func commit() async throws {}

    func disconnect() async {
        await Task.yield()
        await MainActor.run { completedDisconnects += 1 }
    }
}

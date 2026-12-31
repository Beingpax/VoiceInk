import Foundation
import enum LLMkit.ElevenLabsStreamingError
import Testing
@testable import VoiceInk

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct StalledStreamingTests {
    @Test(arguments: [StalledProvider.Step.send, .commit])
    func stalledCloudConnectionFallsBackToTheRecording(at step: StalledProvider.Step) async throws {
        let provider = StalledProvider(step: step)

        let text = try await transcribe(with: provider, for: .deepgram, releasedAfter: .seconds(5))

        #expect(text == "Batch transcript")
        #expect(provider.isStalled, "The transcript waited for the stalled connection")
        #expect(provider.commits == (step == .commit ? 1 : 0))
    }

    @Test func abandonedConnectionGetsNoMoreAudio() async throws {
        let provider = StalledProvider(step: .send)
        _ = try await transcribe(with: provider, for: .deepgram, releasedAfter: .seconds(5))

        provider.letGo()
        try await Task.sleep(for: .milliseconds(200))

        #expect(provider.receivedChunks == 1)
    }

    @Test(arguments: [StalledProvider.Step.send, .commit], [ModelProvider.deepgram, .cartesia])
    func cancelEndsTheWaitForAStalledConnection(
        at step: StalledProvider.Step, for modelProvider: ModelProvider
    ) async throws {
        let provider = StalledProvider(step: step)

        await #expect(throws: CancellationError.self) {
            try await transcribe(
                with: provider, for: modelProvider, sendTimeout: .seconds(10), releasedAfter: .seconds(5),
                canceledWhenStalled: true)
        }

        #expect(provider.isStalled, "The cancel waited for the stalled connection")
    }

    @Test(arguments: [ModelProvider.deepgram, .fluidAudio])
    func cancelDuringTheSendSkipsTheCommit(for modelProvider: ModelProvider) async throws {
        let provider = StalledProvider(step: .send)

        await #expect(throws: CancellationError.self) {
            try await transcribe(
                with: provider, for: modelProvider, sendTimeout: .seconds(10), releasedAfter: .milliseconds(500),
                canceledWhenStalled: true)
        }

        #expect(provider.commits == 0)
    }

    /// The session decides by the error whether a batch request makes sense.
    @Test func commitErrorReachesTheSession() async throws {
        let quotaError = ElevenLabsStreamingError.server(type: "quota_exceeded", message: "No credits left")
        let provider = StalledProvider(step: nil, commitError: quotaError)

        await #expect(throws: ElevenLabsStreamingError.self) {
            try await transcribe(with: provider, for: .deepgram, sendTimeout: .seconds(10))
        }
    }

    @Test func workingCloudConnectionKeepsTheStreamedTranscript() async throws {
        let provider = StalledProvider(step: nil)

        let text = try await transcribe(with: provider, for: .deepgram, sendTimeout: .seconds(10))

        #expect(text == "Streamed transcript")
        #expect(provider.receivedChunks == 3)
    }

    /// A local engine can lag behind the recording on a slow Mac, and starting over would take even longer.
    /// Cartesia has no batch transcription to fall back to.
    @Test(arguments: [ModelProvider.fluidAudio, .cartesia])
    func slowProviderWithoutAUsefulFallbackIsWaitedFor(_ modelProvider: ModelProvider) async throws {
        let provider = StalledProvider(step: .send)

        let text = try await transcribe(
            with: provider, for: modelProvider, sendTimeout: .milliseconds(100), releasedAfter: .milliseconds(500))

        #expect(text == "Streamed transcript")
        #expect(provider.receivedChunks == 3)
    }

    /// Records three chunks and stops. The provider lets go of the stalled step after `releasedAfter`.
    private func transcribe(
        with provider: StalledProvider, for modelProvider: ModelProvider,
        sendTimeout: Duration = .milliseconds(500), releasedAfter: Duration = .zero,
        canceledWhenStalled: Bool = false
    ) async throws -> String {
        let model = try #require(TranscriptionModelRegistry.models.first { $0.provider == modelProvider })
        let service = TestStreamingService(provider: provider, sendTimeout: sendTimeout)
        let session = StreamingTranscriptionSession(streamingService: service, fallbackService: BatchService())
        let configuration = TranscriptionRuntimeConfiguration(
            mode: ModeConfig(name: "Test", isAIEnhancementEnabled: false), model: model, language: "en",
            isRealtimeEnabled: true)

        let sendChunk = try #require(
            try await session.prepare(configuration: configuration, vocabulary: RecordingVocabulary()))
        while !service.isActive { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<3 { sendChunk(Data(count: 320)) }
        while provider.receivedChunks == 0 { try await Task.sleep(for: .milliseconds(5)) }

        if canceledWhenStalled {
            Task {
                repeat { try await Task.sleep(for: .milliseconds(50)) } while provider.isStalled && !provider.isWaitedFor
                session.cancel()
            }
        }
        Task {
            try await Task.sleep(for: releasedAfter)
            provider.letGo()
        }
        return try await session.transcribe(
            audioURL: URL(fileURLWithPath: "/recording.wav"), vocabulary: RecordingVocabulary())
    }
}

private final class TestStreamingService: StreamingTranscriptionService {
    private let provider: StalledProvider

    init(provider: StalledProvider, sendTimeout: Duration) {
        self.provider = provider
        super.init(sendTimeout: sendTimeout)
    }

    override func createProvider(
        for model: any TranscriptionModel, vocabulary: RecordingVocabulary
    ) -> StreamingTranscriptionProvider { provider }
}

/// Behaves like a socket whose server stopped reading: sending and disconnecting hang, and canceling the task doesn't help.
final class StalledProvider: StreamingTranscriptionProvider, @unchecked Sendable {
    enum Step { case send, commit }

    let transcriptionEvents = AsyncStream<StreamingTranscriptionEvent> { _ in }
    let finalizationEvents: AsyncStream<String>?
    private let finalization: AsyncStream<String>.Continuation
    private let step: Step?
    private let commitError: Error?
    private let lock = NSLock()
    private var stalled: Bool
    private var chunks = 0
    private var commitCalls = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(step: Step?, commitError: Error? = nil) {
        self.step = step
        self.commitError = commitError
        stalled = step != nil
        (finalizationEvents, finalization) = AsyncStream.makeStream(of: String.self)
    }

    var isStalled: Bool { lock.withLock { stalled } }
    var isWaitedFor: Bool { lock.withLock { !waiting.isEmpty } }
    var commits: Int { lock.withLock { commitCalls } }
    var receivedChunks: Int { lock.withLock { chunks } }

    func connect(model: any TranscriptionModel, language: String?) async throws {}

    func sendAudioChunk(_ data: Data) async throws {
        lock.withLock { chunks += 1 }
        if step == .send { await waitWhileStalled() }
    }

    func commit() async throws {
        lock.withLock { commitCalls += 1 }
        if step == .commit { await waitWhileStalled() }
        if let commitError { throw commitError }
        finalization.yield("Streamed transcript")
    }

    func disconnect() async { await waitWhileStalled() }

    func letGo() {
        let resumed = lock.withLock {
            stalled = false
            defer { waiting = [] }
            return waiting
        }
        resumed.forEach { $0.resume() }
    }

    private func waitWhileStalled() async {
        await withCheckedContinuation { continuation in
            let goesOn = lock.withLock {
                if stalled { waiting.append(continuation) }
                return !stalled
            }
            if goesOn { continuation.resume() }
        }
    }
}

private struct BatchService: TranscriptionService {
    func transcribe(audioURL: URL, model: any TranscriptionModel, context: TranscriptionRequestContext) async throws -> String {
        "Batch transcript"
    }
}

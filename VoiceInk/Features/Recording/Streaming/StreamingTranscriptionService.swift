import Foundation
import os

/// Sendable source that bridges audio chunks from any thread into an AsyncStream.
private final class AudioChunkSource: @unchecked Sendable {
    let stream: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation

    init() {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Data.self,
            bufferingPolicy: .bufferingOldest(2_048)
        )
        self.stream = stream
        self.continuation = continuation
    }

    deinit {
        continuation.finish()
    }

    func send(_ data: Data) -> Bool {
        switch continuation.yield(data) {
        case .enqueued(_):
            return true
        case .dropped(_), .terminated:
            return false
        @unknown default:
            return false
        }
    }

    func finish() {
        continuation.finish()
    }
}

private final class StreamingMetrics: @unchecked Sendable {
    private let lock = NSLock()
    private var receivedChunks = 0
    private var receivedBytes = 0
    private var sentChunks = 0
    private var sentBytes = 0
    private var droppedChunks = 0
    private var droppedBytes = 0

    func reset() {
        lock.lock()
        receivedChunks = 0
        receivedBytes = 0
        sentChunks = 0
        sentBytes = 0
        droppedChunks = 0
        droppedBytes = 0
        lock.unlock()
    }

    func recordReceived(_ byteCount: Int) {
        lock.lock()
        receivedChunks += 1
        receivedBytes += byteCount
        lock.unlock()
    }

    func recordSent(_ byteCount: Int) {
        lock.lock()
        sentChunks += 1
        sentBytes += byteCount
        lock.unlock()
    }

    func recordDropped(_ byteCount: Int) {
        lock.lock()
        droppedChunks += 1
        droppedBytes += byteCount
        lock.unlock()
    }

    func snapshot() -> (
        receivedChunks: Int,
        receivedBytes: Int,
        sentChunks: Int,
        sentBytes: Int,
        droppedChunks: Int,
        droppedBytes: Int
    ) {
        lock.lock()
        defer { lock.unlock() }
        return (receivedChunks, receivedBytes, sentChunks, sentBytes, droppedChunks, droppedBytes)
    }
}

/// Lifecycle states for a streaming transcription session.
enum StreamingState {
    case idle
    case connecting
    case streaming
    case committing
    case done
    case failed
    case cancelled
}

enum StreamingStopResult {
    case finalized(text: String)
    case requiresBatchFallback
}

private enum StreamingFinalizationWait {
    case provider(AsyncStream<String>)
    case committedEvent(AsyncStream<Void>)
}

/// Manages a streaming transcription lifecycle: buffers audio chunks, sends them to the provider, and collects the final text.
@MainActor
class StreamingTranscriptionService {

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "StreamingTranscriptionService")
    private var provider: StreamingTranscriptionProvider?
    private var sendTask: Task<Void, Never>?
    private var eventConsumerTask: Task<Void, Never>?
    private let chunkSource = AudioChunkSource()
    private var state: StreamingState = .idle
    private var committedSegments: [String] = []
    private let fluidAudioService: FluidAudioTranscriptionService?
    private let transcribeCppService: TranscribeCppTranscriptionService?
    private var onPartialTranscript: ((String) -> Void)?
    private let metrics = StreamingMetrics()
    private var stopStartedAt: Date?
    private var firstPartialLogged = false
    private var firstCommitLogged = false
    /// How long sending the rest of the audio, and then the commit, may take before the recording goes to batch instead.
    private let sendTimeout: Duration
    /// Nil for a local engine.
    private var cloudProvider: (any CloudProvider)?
    /// Ends the wait for a step that sends to a cloud provider.
    private var pendingStep: AsyncThrowingStream<Void, Error>.Continuation?

    init(
        fluidAudioService: FluidAudioTranscriptionService? = nil,
        transcribeCppService: TranscribeCppTranscriptionService? = nil,
        sendTimeout: Duration = .seconds(10),
        onPartialTranscript: ((String) -> Void)? = nil
    ) {
        self.sendTimeout = sendTimeout
        self.fluidAudioService = fluidAudioService
        self.transcribeCppService = transcribeCppService
        self.onPartialTranscript = onPartialTranscript
    }

    deinit {
        onPartialTranscript = nil
        sendTask?.cancel()
        eventConsumerTask?.cancel()
        chunkSource.finish()
        commitSignal?.finish()
    }

    /// Signal used to notify `waitForFinalCommit` when a new committed segment arrives.
    private var commitSignal: AsyncStream<Void>.Continuation?

    /// Whether the streaming connection is fully established and actively sending.
    var isActive: Bool { state == .streaming || state == .committing }

    /// Start a streaming transcription session for the given model.
    func startStreaming(model: any TranscriptionModel, context: TranscriptionRequestContext) async throws {
        try Task.checkCancellation()
        let start = Date()
        state = .connecting
        committedSegments = []
        metrics.reset()
        firstPartialLogged = false
        firstCommitLogged = false

        let provider = createProvider(for: model, vocabulary: context.vocabulary ?? RecordingVocabulary())
        self.provider = provider
        cloudProvider = CloudProviderRegistry.provider(for: model.provider)

        let selectedLanguage = context.language ?? "auto"
        logger.notice(
            "Streaming start requested model=\(model.displayName, privacy: .public) language=\(selectedLanguage, privacy: .public)"
        )

        try await ZoomScribeRequestOptions.$textPolishingRequested.withValue(context.zoomTextPolishingEnabled) {
            try await provider.connect(model: model, language: selectedLanguage)
        }

        // If cancel() was called while we were awaiting the connection, tear down immediately.
        if state == .cancelled {
            await provider.disconnect()
            self.provider = nil
            return
        }

        state = .streaming
        startSendLoop()
        startEventConsumer()

        logger.notice(
            "Streaming connected model=\(model.displayName, privacy: .public) elapsed=\(Date().timeIntervalSince(start), format: .fixed(precision: 3), privacy: .public)s"
        )
    }

    /// Buffers an audio chunk for sending. Safe to call from the recorder processing queue.
    nonisolated func sendAudioChunk(_ data: Data) {
        metrics.recordReceived(data.count)
        if !chunkSource.send(data) {
            metrics.recordDropped(data.count)
        }
    }

    /// Stops streaming and follows the provider's requested finalization path.
    func stopAndFinalize() async throws -> StreamingStopResult {
        guard let provider = provider, state == .streaming else {
            throw StreamingTranscriptionError.notConnected
        }

        if provider is FluidAudioUnifiedStreamingProvider, metrics.snapshot().droppedChunks > 0 {
            logger.warning("Unified streaming dropped audio; using the full recording for batch transcription")
            state = .done
            await cleanupStreaming()
            return .requiresBatchFallback
        }

        if provider.stopDisposition == .useBatchFallback {
            logger.notice("Streaming provider requested full batch fallback")
            state = .done
            await cleanupStreaming()
            return .requiresBatchFallback
        }

        state = .committing
        stopStartedAt = Date()
        let beforeDrain = metrics.snapshot()
        logger.notice(
            "Streaming stop requested receivedChunks=\(beforeDrain.receivedChunks, privacy: .public) sentChunks=\(beforeDrain.sentChunks, privacy: .public) droppedChunks=\(beforeDrain.droppedChunks, privacy: .public) receivedBytes=\(beforeDrain.receivedBytes, privacy: .public) sentBytes=\(beforeDrain.sentBytes, privacy: .public) droppedBytes=\(beforeDrain.droppedBytes, privacy: .public)"
        )

        // Finish the chunk source so the send loop drains remaining chunks and exits naturally.
        guard try await drainRemainingChunks() else { return abandonStalledStream() }
        // A cancel also ends the send loop, so the drain can finish without an error.
        guard state == .committing else { throw CancellationError() }

        // Providers with a documented terminal acknowledgement expose an authoritative
        // full-transcript stream. All other providers retain the existing committed-event behavior.
        let finalizationWait: StreamingFinalizationWait
        if let finalizationEvents = provider.finalizationEvents {
            finalizationWait = .provider(finalizationEvents)
        } else {
            // Set up the commit signal BEFORE sending commit to avoid a race with the response.
            let (signalStream, signalContinuation) = AsyncStream.makeStream(of: Void.self)
            self.commitSignal = signalContinuation
            finalizationWait = .committedEvent(signalStream)
        }

        // Send commit to finalize any remaining audio
        do {
            guard try await finishesInTime({ try await provider.commit() }) else { return abandonStalledStream() }
        } catch {
            commitSignal?.finish()
            commitSignal = nil
            logger.error("Failed to send commit: \(error, privacy: .public)")
            state = .failed
            await cleanupStreaming()
            throw error
        }

        let finalText: String
        switch finalizationWait {
        case .provider(let events):
            let finalization = await waitForExplicitFinalization(events: events)
            guard finalization.received else {
                logger.warning("Provider did not confirm full stream finalization; using batch fallback")
                state = .done
                await cleanupStreaming()
                return .requiresBatchFallback
            }
            finalText = finalization.text
        case .committedEvent(let signalStream):
            finalText = await waitForFinalCommit(signalStream: signalStream)
        }
        if let stopStartedAt {
            logger.notice(
                "Streaming stop completed elapsed=\(Date().timeIntervalSince(stopStartedAt), format: .fixed(precision: 3), privacy: .public)s finalChars=\(finalText.count, privacy: .public)"
            )
        }

        state = .done
        await cleanupStreaming()

        return .finalized(text: finalText)
    }

    /// Cancels the streaming session without waiting for results.
    func cancel() {
        state = .cancelled
        onPartialTranscript = nil
        eventConsumerTask?.cancel()
        eventConsumerTask = nil
        sendTask?.cancel()
        sendTask = nil
        chunkSource.finish()

        pendingStep?.finish(throwing: CancellationError())
        pendingStep = nil

        // Clean up commit signal if waiting
        commitSignal?.finish()
        commitSignal = nil

        let providerToDisconnect = provider
        provider = nil

        Task {
            await providerToDisconnect?.disconnect()
        }

        committedSegments = []
        logger.notice("Streaming cancelled")
    }

    // MARK: - Private

    func createProvider(
        for model: any TranscriptionModel, vocabulary: RecordingVocabulary
    ) -> StreamingTranscriptionProvider {
        if model.provider == .fluidAudio {
            if FluidAudioModelManager.isNemotronModel(named: model.name) {
                return FluidAudioNemotronStreamingProvider()
            }

            if FluidAudioModelManager.isParakeetUnifiedModel(named: model.name) {
                guard let fluidAudioService else {
                    fatalError("FluidAudioTranscriptionService required for Unified streaming")
                }
                return FluidAudioUnifiedStreamingProvider(fluidAudioService: fluidAudioService)
            }

            guard let fluidAudioService else {
                fatalError(
                    "FluidAudioTranscriptionService required for FluidAudio streaming. Ensure it is passed to StreamingTranscriptionService."
                )
            }
            return FluidAudioStreamingProvider(fluidAudioService: fluidAudioService)
        }
        if model.provider == .transcribeCpp {
            guard let transcribeCppService else {
                fatalError("TranscribeCppTranscriptionService required for transcribe.cpp streaming")
            }
            return TranscribeCppStreamingProvider(
                transcribeCppService: transcribeCppService,
                transcribeIntervalSeconds: CohereMetalSupport.activeBundle(for: model.name)?.streamingIntervalSeconds
                    ?? TranscribeCppModelCatalog.artifact(for: model.name)?.streamingIntervalSeconds ?? 1.0
            )
        }
        guard let cloudProvider = CloudProviderRegistry.provider(for: model.provider),
            let streamingProvider = cloudProvider.makeStreamingProvider(vocabulary: vocabulary)
        else {
            fatalError(
                "Unsupported streaming provider: \(model.provider). Check shouldUseRealtimeTranscription() before calling startStreaming()."
            )
        }
        return streamingProvider
    }

    /// Consumes audio chunks from the AsyncStream and sends them to the provider.
    private func startSendLoop() {
        let source = chunkSource
        let provider = provider
        let metrics = metrics
        let logger = logger

        sendTask = Task.detached {
            for await chunk in source.stream {
                // The stream still hands out its buffered chunks after a cancel.
                if Task.isCancelled { return }
                do {
                    try await provider?.sendAudioChunk(chunk)
                    metrics.recordSent(chunk.count)
                } catch {
                    let desc = error.localizedDescription
                    logger.error("Failed to send audio chunk: \(desc, privacy: .public)")
                }
            }
        }
    }

    /// Finishes the chunk source and waits for the send loop to process all remaining buffered chunks.
    /// Returns false if a cloud provider doesn't take them in time.
    private func drainRemainingChunks() async throws -> Bool {
        let start = Date()
        chunkSource.finish()
        let sendTask = sendTask
        let isDrained = try await finishesInTime { await sendTask?.value }
        let snapshot = metrics.snapshot()
        logger.notice(
            "Streaming drain finished drained=\(isDrained, privacy: .public) elapsed=\(Date().timeIntervalSince(start), format: .fixed(precision: 3), privacy: .public)s receivedChunks=\(snapshot.receivedChunks, privacy: .public) sentChunks=\(snapshot.sentChunks, privacy: .public) droppedChunks=\(snapshot.droppedChunks, privacy: .public) receivedBytes=\(snapshot.receivedBytes, privacy: .public) sentBytes=\(snapshot.sentBytes, privacy: .public) droppedBytes=\(snapshot.droppedBytes, privacy: .public)"
        )
        return isDrained
    }

    /// Runs a step that sends to the provider. Returns false if a cloud provider doesn't take the data in time.
    /// The step is left behind then, because a send on a stalled socket ignores cancellation.
    private func finishesInTime(_ step: @escaping @MainActor () async throws -> Void) async throws -> Bool {
        // A local engine always gets there, and starting over with the whole recording would take longer.
        guard let cloudProvider else {
            try await step()
            return true
        }

        let (results, result) = AsyncThrowingStream.makeStream(of: Void.self)
        pendingStep = result
        Task {
            do {
                try await step()
                result.yield()
                result.finish()
            } catch {
                result.finish(throwing: error)
            }
        }
        // A streaming-only provider has no batch transcription to fall back to, so only a cancel ends the wait.
        let timer = cloudProvider.isStreamingOnly ? nil : Task { [sendTimeout] in
            try await Task.sleep(for: sendTimeout)
            result.finish()
        }
        defer {
            timer?.cancel()
            pendingStep = nil
        }

        for try await _ in results { return true }
        return false
    }

    /// Gives up on the connection without waiting for the disconnect, which can be stuck on the same socket.
    private func abandonStalledStream() -> StreamingStopResult {
        logger.warning("Streaming connection stalled; using the full recording for batch transcription")
        cancel()
        return .requiresBatchFallback
    }

    /// Consumes transcription events throughout the session, accumulating committed segments.
    private func startEventConsumer() {
        guard let provider = provider else { return }
        let events = provider.transcriptionEvents

        eventConsumerTask = Task.detached { [weak self] in
            for await event in events {
                guard let self = self else { break }
                switch event {
                case .committed(let text):
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    await MainActor.run {
                        if !self.firstCommitLogged {
                            self.firstCommitLogged = true
                            let elapsed = self.stopStartedAt.map { Date().timeIntervalSince($0) } ?? 0
                            self.logger.notice(
                                "Streaming first committed event chars=\(trimmed.count, privacy: .public) stopElapsed=\(elapsed, format: .fixed(precision: 3), privacy: .public)s"
                            )
                        }
                        if !trimmed.isEmpty {
                            self.committedSegments.append(trimmed)
                        }
                        // Refresh the live preview so it keeps showing the full running transcript
                        // after a commit (instead of resetting to empty until the next partial).
                        if self.state == .streaming {
                            self.onPartialTranscript?(self.committedSegments.joined(separator: " "))
                        }
                        if self.state == .committing {
                            self.commitSignal?.yield()
                        }
                    }
                case .partial(let text):
                    await MainActor.run {
                        if !self.firstPartialLogged {
                            self.firstPartialLogged = true
                            self.logger.notice("Streaming first partial event chars=\(text.count, privacy: .public)")
                        }
                        if self.state == .streaming {
                            let prefix = self.committedSegments.joined(separator: " ")
                            let display: String
                            if prefix.isEmpty {
                                display = text
                            } else if text.hasPrefix(prefix) || text.hasPrefix(prefix + " ") {
                                // Provider already sends cumulative partials (e.g. FluidAudio fullText).
                                display = text
                            } else {
                                display = prefix + " " + text
                            }
                            self.onPartialTranscript?(display)
                        }
                    }
                case .sessionStarted:
                    break
                case .error(let error):
                    await MainActor.run {
                        self.logger.error("Streaming event error: \(error, privacy: .public)")
                    }
                }
            }
        }
    }

    /// Waits for the server to acknowledge our explicit commit, with a 10-second timeout.
    private func waitForFinalCommit(signalStream: AsyncStream<Void>) async -> String {
        // Race: wait for commit acknowledgment vs timeout
        let receivedInTime = await withTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                for await _ in signalStream {
                    return true
                }
                return false
            }

            group.addTask {
                try? await Task.sleep(nanoseconds: 10_000_000_000)  // 10 seconds
                return false
            }

            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
        logger.notice(
            "Streaming final wait finished received=\(receivedInTime, privacy: .public) segments=\(self.committedSegments.count, privacy: .public)"
        )

        // Clean up the signal
        commitSignal?.finish()
        commitSignal = nil

        if !receivedInTime && committedSegments.isEmpty {
            logger.warning("No transcript received from streaming")
        }

        return committedSegments.isEmpty ? "" : committedSegments.joined(separator: " ")
    }

    /// Waits for a provider's documented end-of-stream acknowledgement and authoritative full transcript.
    private func waitForExplicitFinalization(events: AsyncStream<String>) async -> (received: Bool, text: String) {
        let result = await withTaskGroup(of: (Bool, String).self) { group in
            group.addTask {
                for await text in events {
                    return (true, text)
                }
                return (false, "")
            }

            group.addTask {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                return (false, "")
            }

            let result = await group.next() ?? (false, "")
            group.cancelAll()
            return result
        }

        logger.notice(
            "Streaming explicit finalization finished received=\(result.0, privacy: .public) chars=\(result.1.count, privacy: .public)"
        )
        return (result.0, result.1)
    }

    private func cleanupStreaming() async {
        onPartialTranscript = nil
        eventConsumerTask?.cancel()
        eventConsumerTask = nil
        sendTask?.cancel()
        sendTask = nil
        chunkSource.finish()
        commitSignal?.finish()
        commitSignal = nil
        await provider?.disconnect()
        provider = nil
        state = .idle
        committedSegments = []
    }
}

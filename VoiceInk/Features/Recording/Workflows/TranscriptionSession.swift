import Foundation
import LLMkit
import os

/// Encapsulates a single recording-to-transcription lifecycle (streaming or file-based).
@MainActor
protocol TranscriptionSession: AnyObject {
    /// Prepares the session. Returns an audio chunk callback for streaming, or nil for file-based.
    func prepare(
        configuration: TranscriptionRuntimeConfiguration,
        vocabulary: RecordingVocabulary
    ) async throws -> ((Data) -> Void)?

    /// Called after recording stops. Returns the final transcribed text.
    func transcribe(audioURL: URL, vocabulary: RecordingVocabulary) async throws -> String

    /// Cancel the session and clean up resources.
    func cancel()
    func finishPreparation() async
}

extension TranscriptionSession {
    func finishPreparation() async {}
}

// MARK: - File-Based Session

/// File-based session: records to file, uploads after stop.
@MainActor
final class FileTranscriptionSession: TranscriptionSession {
    private let service: TranscriptionService
    private var model: (any TranscriptionModel)?
    private var context: TranscriptionRequestContext = .currentDefaults
    private var prepareTask: Task<Void, Never>?

    init(service: TranscriptionService) {
        self.service = service
    }

    func prepare(
        configuration: TranscriptionRuntimeConfiguration,
        vocabulary: RecordingVocabulary
    ) async throws -> ((Data) -> Void)? {
        self.model = configuration.model
        self.context = configuration.requestContext.withVocabulary(vocabulary).scoped(to: configuration.model)
        // The GPU engine loads and keeps its clocks up while the user speaks.
        if let service = service as? TranscribeCppTranscriptionService, let model = configuration.model as? TranscribeCppModel {
            prepareTask = Task { await service.prepareForRecording(model) }
        }
        return nil
    }

    func transcribe(audioURL: URL, vocabulary: RecordingVocabulary) async throws -> String {
        guard let model = model else {
            throw VoiceInkEngineError.transcriptionFailed
        }
        // Let prepare finish first, or it could start keep-warm after this transcription ends it.
        await prepareTask?.value
        prepareTask = nil
        return try await service.transcribe(
            audioURL: audioURL, model: model, context: context.withVocabulary(vocabulary)
        )
    }

    func cancel() {
        if let service = service as? TranscribeCppTranscriptionService {
            let prepareTask = prepareTask
            self.prepareTask = nil
            // End only after prepare has run, so a quick cancel can't be overtaken by it.
            Task {
                await prepareTask?.value
                await service.endRecording()
            }
        }
    }
}

// MARK: - Streaming Session

/// Streaming session with automatic fallback to file-based upload on failure.
@MainActor
final class StreamingTranscriptionSession: TranscriptionSession {
    private let streamingService: StreamingTranscriptionService
    private let fallbackService: TranscriptionService
    private var model: (any TranscriptionModel)?
    private var context: TranscriptionRequestContext = .currentDefaults
    private var streamingFailed = false
    private var startupError: Error?
    private var startupTask: Task<Void, Never>?
    private var startupTaskID: UUID?
    private var isCancelled = false
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "StreamingTranscriptionSession")

    init(streamingService: StreamingTranscriptionService, fallbackService: TranscriptionService) {
        self.streamingService = streamingService
        self.fallbackService = fallbackService
    }

    func prepare(
        configuration: TranscriptionRuntimeConfiguration,
        vocabulary: RecordingVocabulary
    ) async throws -> ((Data) -> Void)? {
        let model = configuration.model
        let context = configuration.requestContext.withVocabulary(vocabulary).scoped(to: model)

        self.model = model
        self.context = context
        isCancelled = false
        streamingFailed = false
        startupError = nil
        logger.notice("Streaming session prepare model=\(model.displayName, privacy: .public)")

        // Start the provider in the background.
        let service = streamingService
        let callback: (Data) -> Void = { [weak service] data in
            service?.sendAudioChunk(data)
        }

        startupTask?.cancel()
        let taskID = UUID()
        startupTaskID = taskID
        startupTask = Task { [weak self] in
            guard let self = self else { return }
            defer {
                if self.startupTaskID == taskID {
                    self.startupTask = nil
                    self.startupTaskID = nil
                }
            }
            guard !Task.isCancelled else { return }

            do {
                let start = Date()
                try await self.streamingService.startStreaming(model: model, context: context)
                guard !Task.isCancelled else {
                    self.streamingService.cancel()
                    return
                }
                self.logger.notice(
                    "Streaming session connected model=\(model.displayName, privacy: .public) elapsed=\(Date().timeIntervalSince(start), format: .fixed(precision: 3), privacy: .public)s"
                )
            } catch is CancellationError {
                self.streamingService.cancel()
            } catch {
                guard !Task.isCancelled else { return }
                let desc = error.localizedDescription
                self.logger.error("❌ Failed to start streaming: \(desc, privacy: .public)")
                self.streamingFailed = true
                self.startupError = error
            }
        }

        return callback
    }

    func transcribe(audioURL: URL, vocabulary: RecordingVocabulary) async throws -> String {
        guard let model = model else {
            throw VoiceInkEngineError.transcriptionFailed
        }

        // A short Stop keeps audio buffered during connection startup, so wait for it. Startup also
        // decides whether an ElevenLabs error still allows batch fallback.
        await startupTask?.value
        try checkCancellation()
        let isUnified = model.provider == .fluidAudio
            && FluidAudioModelManager.isParakeetUnifiedModel(named: model.name)
        let requiresStreaming = CloudProviderRegistry.provider(for: model.provider)?.isStreamingOnly == true
        if let error = startupError as? ElevenLabsStreamingError, !error.allowsBatchFallback {
            stopStreaming()
            throw error
        }
        if !isUnified, !requiresStreaming, !streamingService.isActive {
            streamingFailed = true
        }

        if !streamingFailed {
            do {
                let start = Date()
                logger.notice("Streaming stop/transcribe started model=\(model.displayName, privacy: .public)")
                let result = try await streamingService.stopAndFinalize(batchFallbackAvailable: !requiresStreaming)
                try checkCancellation()
                switch result {
                case .finalized(let text):
                    logger.notice(
                        "Streaming transcript received elapsed=\(Date().timeIntervalSince(start), format: .fixed(precision: 3), privacy: .public)s chars=\(text.count, privacy: .public)"
                    )
                    return text
                case .requiresBatchFallback:
                    logger.notice("Streaming provider requested full batch transcription")
                }
            } catch {
                if isCancelled || Task.isCancelled || error is CancellationError {
                    throw CancellationError()
                }
                if let error = error as? ElevenLabsStreamingError, !error.allowsBatchFallback {
                    throw error
                }
                logger.error("❌ Streaming failed, falling back to batch: \(error, privacy: .public)")
            }
        }

        stopStreaming()
        // A stream abandoned at its finish deadline may still be running; the owning preparation awaits
        // its teardown, so batch only waits for startup.
        await startupTask?.value
        try checkCancellation()

        let fallbackStart = Date()
        logger.notice(
            "Using batch fallback for \(model.displayName, privacy: .public) file=\(audioURL.lastPathComponent, privacy: .public)"
        )
        let text = try await fallbackService.transcribe(
            audioURL: audioURL, model: model, context: context.withVocabulary(vocabulary)
        )
        logger.notice(
            "Batch fallback completed elapsed=\(Date().timeIntervalSince(fallbackStart), format: .fixed(precision: 3), privacy: .public)s chars=\(text.count, privacy: .public)"
        )
        return text
    }

    private func checkCancellation() throws {
        try Task.checkCancellation()
        guard !isCancelled else { throw CancellationError() }
    }

    func cancel() {
        isCancelled = true
        stopStreaming()
    }

    /// Keeps the startup task so finishPreparation can await its teardown.
    private func stopStreaming() {
        startupTask?.cancel()
        streamingService.cancel()
    }

    func finishPreparation() async {
        let startup = startupTask
        await startup?.value
        await streamingService.finishCancellation()
    }
}

import Foundation
import os

/// Agreement-based live transcription for transcribe.cpp models that return word timings.
final class TranscribeCppStreamingProvider: StreamingTranscriptionProvider {

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscribeCppStreaming")
    private let transcribeCppService: TranscribeCppTranscriptionService
    private var eventsContinuation: AsyncStream<StreamingTranscriptionEvent>.Continuation?

    private(set) var transcriptionEvents: AsyncStream<StreamingTranscriptionEvent>

    private var audioBuffer: [Float] = []
    private let bufferLock = NSLock()
    private let sampleRate: Double = 16000.0
    // Samples trimmed from buffer front; subtract from absolute indices for buffer-relative access.
    private var trimmedSampleCount: Int = 0

    private var model: TranscribeCppModel?
    private var language: String?
    private let agreementEngine: WordAgreementEngine
    private let transcribeIntervalSeconds: Double

    private var transcriptionTask: Task<Void, Never>?
    private var isTranscribing = false
    private var lastTranscribedSampleCount = 0
    private let stateLock = NSLock()
    private var confirmedSegmentCount = 0
    // Live text is joined with spaces, so Chinese and Japanese finish with a batch pass instead.
    private var sawSpacelessScript = false
    private let minimumConfirmedSegmentsForStreamingFinalization = 3
    // Model this session keeps loaded; released once on disconnect.
    private var heldModelName: String?
    private let minimumAudioSamples = 16_000
    private let minNewSamples = 8_000

    var stopDisposition: StreamingStopDisposition {
        stateLock.withLock {
            sawSpacelessScript || confirmedSegmentCount < minimumConfirmedSegmentsForStreamingFinalization
                ? .useBatchFallback
                : .finalizeStreaming
        }
    }

    init(transcribeCppService: TranscribeCppTranscriptionService, transcribeIntervalSeconds: Double = 1.0) {
        self.transcribeCppService = transcribeCppService
        self.transcribeIntervalSeconds = transcribeIntervalSeconds
        // These models report no word confidence, so agreement across passes decides alone.
        self.agreementEngine = WordAgreementEngine(config: AgreementConfig(transcribeIntervalSeconds: transcribeIntervalSeconds))

        var continuation: AsyncStream<StreamingTranscriptionEvent>.Continuation!
        transcriptionEvents = AsyncStream { continuation = $0 }
        eventsContinuation = continuation
    }

    deinit {
        transcriptionTask?.cancel()
        eventsContinuation?.finish()
        releaseHeldModel()
    }

    func connect(model: any TranscriptionModel, language: String?) async throws {
        guard let transcribeCppModel = model as? TranscribeCppModel else {
            throw StreamingTranscriptionError.connectionFailed("Unsupported transcription model")
        }
        guard try await transcribeCppService.supportsWordTimings(for: transcribeCppModel) else {
            throw StreamingTranscriptionError.connectionFailed("\(model.displayName) does not report word timings")
        }
        // Hold the model for the whole session so passes don't unload and reload it.
        releaseHeldModel()
        try await transcribeCppService.beginHold(for: transcribeCppModel)
        stateLock.withLock { heldModelName = transcribeCppModel.name }
        self.model = transcribeCppModel
        self.language = language

        agreementEngine.reset()
        bufferLock.withLock {
            audioBuffer = []
            trimmedSampleCount = 0
        }
        lastTranscribedSampleCount = 0
        stateLock.withLock {
            confirmedSegmentCount = 0
            sawSpacelessScript = false
        }

        startTranscriptionLoop()

        eventsContinuation?.yield(.sessionStarted)
        logger.notice("transcribe.cpp agreement streaming started for \(model.displayName, privacy: .public)")
    }

    func sendAudioChunk(_ data: Data) async throws {
        let samples = PCMAudioConverter.float32Samples(fromPCM16Data: data)
        bufferLock.withLock {
            audioBuffer.append(contentsOf: samples)
        }
    }

    func commit() async throws {
        transcriptionTask?.cancel()
        await transcriptionTask?.value
        transcriptionTask = nil

        // Run a clean final pass on the unconfirmed audio portion.
        let remainingText = await transcribeRemainingAudio() ?? ""
        eventsContinuation?.yield(.committed(text: remainingText))
    }

    func disconnect() async {
        transcriptionTask?.cancel()
        await transcriptionTask?.value
        transcriptionTask = nil
        model = nil
        releaseHeldModel()

        bufferLock.withLock {
            audioBuffer = []
            trimmedSampleCount = 0
        }
        agreementEngine.reset()

        eventsContinuation?.finish()
        logger.notice("transcribe.cpp agreement streaming disconnected")
    }

    // MARK: - Private

    private func startTranscriptionLoop() {
        let interval = transcribeIntervalSeconds
        transcriptionTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await self?.runTranscriptionPass()
            }
        }
    }

    private func runTranscriptionPass() async {
        guard !isTranscribing, let model else { return }

        let absoluteSampleCount = bufferLock.withLock {
            trimmedSampleCount + audioBuffer.count
        }
        guard absoluteSampleCount - lastTranscribedSampleCount >= minNewSamples else { return }
        guard absoluteSampleCount >= minimumAudioSamples else { return }

        isTranscribing = true
        defer { isTranscribing = false }

        // Seek to the start of the first unconfirmed word so it isn't clipped.
        let seekSample = max(0, Int(seekTime * sampleRate))
        guard let audioSlice = audioSlice(from: seekSample), audioSlice.count >= minimumAudioSamples else { return }

        do {
            let result = try await transcribeCppService.transcribeWords(
                samples: audioSlice,
                model: model,
                language: language
            )
            try Task.checkCancellation()
            lastTranscribedSampleCount = absoluteSampleCount
            noteScript(of: result.text)

            guard !result.words.isEmpty else {
                if !result.text.isEmpty {
                    eventsContinuation?.yield(.partial(text: result.text))
                }
                return
            }

            // Word times are relative to the slice; agreement uses the recording's timeline.
            let timeOffset = Double(seekSample) / sampleRate
            let words = result.words.map {
                TimedWord(text: $0.text, startTime: $0.startTime + timeOffset, endTime: $0.endTime + timeOffset)
            }
            let agreementResult = agreementEngine.processTranscriptionResult(words: words)

            let confirmedText = agreementResult.newlyConfirmedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !confirmedText.isEmpty {
                stateLock.withLock {
                    confirmedSegmentCount += 1
                }
                eventsContinuation?.yield(.committed(text: confirmedText))
            }
            if !agreementResult.fullText.isEmpty {
                eventsContinuation?.yield(.partial(text: agreementResult.fullText))
            }

            // Trim audio up to the hypothesis start point, keeping unconfirmed audio intact.
            let newHypothesisStartTime = agreementEngine.hypothesisStartTime
            if newHypothesisStartTime > 0 {
                let samplesToTrim = max(0, Int(newHypothesisStartTime * sampleRate)) - trimmedSampleCount
                if samplesToTrim > 0 {
                    bufferLock.withLock {
                        let actualTrim = min(samplesToTrim, audioBuffer.count)
                        audioBuffer.removeFirst(actualTrim)
                        trimmedSampleCount += actualTrim
                    }
                }
            }
        } catch {
            // A stop cancels the loop, which aborts the native run; that is not a failure.
            if Task.isCancelled || error is CancellationError { return }
            logger.error("Transcription pass failed: \(error, privacy: .public)")
            eventsContinuation?.yield(.error(error))
        }
    }

    // Final transcription of audio after the last confirmed word.
    private func transcribeRemainingAudio() async -> String? {
        guard let model else { return nil }
        let seekSample = max(0, Int(seekTime * sampleRate))
        // Anything shorter than 20 ms is rejected by the runtime.
        guard let samples = audioSlice(from: seekSample), samples.count >= 320 else { return nil }

        do {
            let result = try await transcribeCppService.transcribeWords(
                samples: samples,
                model: model,
                language: language
            )
            noteScript(of: result.text)
            return result.text.isEmpty ? nil : result.text
        } catch {
            logger.error("Final transcription failed: \(error, privacy: .public)")
            return nil
        }
    }

    private var seekTime: Double {
        agreementEngine.hypothesisStartTime > 0
            ? agreementEngine.hypothesisStartTime
            : agreementEngine.confirmedEndTime
    }

    private func audioSlice(from seekSample: Int) -> [Float]? {
        bufferLock.withLock { () -> [Float]? in
            let bufferRelativeSeek = max(0, seekSample - trimmedSampleCount)
            guard bufferRelativeSeek < audioBuffer.count else { return nil }
            return Array(audioBuffer[bufferRelativeSeek...])
        }
    }

    private func releaseHeldModel() {
        guard let name = stateLock.withLock({ () -> String? in
            defer { heldModelName = nil }
            return heldModelName
        }) else { return }
        transcribeCppService.endHold(named: name)
    }

    private func noteScript(of text: String) {
        let isSpaceless = text.unicodeScalars.contains {
            (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value)
        }
        guard isSpaceless else { return }
        stateLock.withLock { sawSpacelessScript = true }
    }
}

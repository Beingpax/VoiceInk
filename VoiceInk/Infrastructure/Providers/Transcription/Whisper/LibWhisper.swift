import Atomics
import Foundation
import os

#if canImport(whisper)
    import whisper
#else
    #error("Unable to import whisper module. Please check your project configuration.")
#endif

// whisper.cpp can poll from a worker thread without Swift task context.
final class WhisperDecodeControl: Sendable {
    private let cancelled = ManagedAtomic(false)
    private let polled = ManagedAtomic(false)
    private let aborted = ManagedAtomic(false)

    var didAbort: Bool { aborted.load(ordering: .acquiring) }

    var hasPolled: Bool { polled.load(ordering: .acquiring) }

    func cancel() { cancelled.store(true, ordering: .releasing) }

    func shouldAbort() -> Bool {
        if !hasPolled { polled.store(true, ordering: .releasing) }
        guard cancelled.load(ordering: .acquiring) else { return false }
        aborted.store(true, ordering: .releasing)
        return true
    }
}

// Meet Whisper C++ constraint: Don't access from more than one thread at a time.
actor WhisperContext {
    private var context: OpaquePointer?
    private var language: String?
    private var languageCString: [CChar]?
    private var prompt: String?
    private var promptCString: [CChar]?
    private var vadModelPath: String?
    /// Benchmark seam; nil keeps `defaultThreadCount`.
    private var threadCountOverride: Int32?
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "WhisperContext")

    init() {}

    init(context: OpaquePointer) {
        self.context = context
    }

    deinit {
        if let context = context {
            whisper_free(context)
        }
    }

    /// Keep request settings, inference and result retrieval in one actor operation.
    nonisolated func transcribeCancellable(
        samples: [Float], request: TranscriptionRequestContext, control: WhisperDecodeControl = .init()
    ) async throws -> String {
        try await withTaskCancellationHandler {
            try await transcribe(samples: samples, request: request, control: control)
        } onCancel: { control.cancel() }
    }

    func transcribe(samples: [Float], request: TranscriptionRequestContext, control: WhisperDecodeControl? = nil) throws -> String {
        try Task.checkCancellation()
        let previousLanguage = language
        let previousPrompt = prompt
        defer {
            language = previousLanguage
            prompt = previousPrompt
        }
        language = request.language
        // whisper.cpp tokenizes the prompt and retains its trailing tokens within its own context limit.
        let promptEcho = WhisperPromptEcho(languagePrompt: request.prompt, hints: request.vocabulary?.terms ?? [])
        prompt = promptEcho.prompt
        let success = fullTranscribe(samples: samples, control: control)
        try Task.checkCancellation()
        guard success else { throw VoiceInkEngineError.whisperCoreFailed }
        return promptEcho.removingEcho(from: segmentTexts()).joined()
    }

    /// Segments with whisper.cpp's times. The caller has already cut the audio to speech, so whisper.cpp's own
    /// voice detection stays off and its times stay on the given samples.
    func transcribeTimed(samples: [Float], request: TranscriptionRequestContext) throws -> [TimedTranscriptSegment] {
        try Task.checkCancellation()
        let previousLanguage = language
        let previousPrompt = prompt
        defer {
            language = previousLanguage
            prompt = previousPrompt
        }
        language = request.language
        let promptEcho = WhisperPromptEcho(languagePrompt: request.prompt, hints: request.vocabulary?.terms ?? [])
        prompt = promptEcho.prompt
        guard fullTranscribe(samples: samples, allowsVAD: false), let context else { throw VoiceInkEngineError.whisperCoreFailed }
        try Task.checkCancellation()
        let segments = (0..<whisper_full_n_segments(context)).map { index in
            TimedTranscriptSegment(
                text: String(cString: whisper_full_get_segment_text(context, index)).trimmingCharacters(in: .whitespaces),
                start: Double(whisper_full_get_segment_t0(context, index)) / 100,
                end: Double(whisper_full_get_segment_t1(context, index)) / 100
            )
        }
        guard !promptEcho.removingEcho(from: segments.map(\.text)).isEmpty else { return [] }
        return segments.filter { !$0.text.isEmpty && !promptEcho.removingEcho(from: [$0.text]).isEmpty }
    }

    func fullTranscribe(samples: [Float], allowsVAD: Bool = true, control: WhisperDecodeControl? = nil) -> Bool {
        guard let context = context else { return false }

        var params = decodingParameters()

        let selectedLanguage = language ?? "auto"
        if selectedLanguage != "auto" {
            languageCString = Array(selectedLanguage.utf8CString)
            params.language = languageCString?.withUnsafeBufferPointer { ptr in
                ptr.baseAddress
            }
        } else {
            languageCString = nil
            params.language = nil
        }

        if prompt != nil {
            promptCString = Array(prompt!.utf8CString)
            params.initial_prompt = promptCString?.withUnsafeBufferPointer { ptr in
                ptr.baseAddress
            }
        } else {
            promptCString = nil
            params.initial_prompt = nil
        }

        // whisper.cpp otherwise feeds each 30 s window's decoded text into the next window, so one
        // repeating window repeats until the end of long recordings. Give the context budget only to
        // the prompt (plus the <|prev|> token) and repeat it in every window, leaving none for decoded text.
        params.n_max_text_ctx = 0
        if let prompt, !prompt.isEmpty {
            var tokens = [whisper_token](repeating: 0, count: 512)
            let tokenCount = whisper_tokenize(context, prompt, &tokens, Int32(tokens.count))
            // A negative count means the prompt needs that many tokens; whisper.cpp keeps its tail.
            let promptTokenCount = abs(tokenCount)
            if promptTokenCount > 0 {
                params.carry_initial_prompt = true
                params.n_max_text_ctx = promptTokenCount + 1
            }
        }

        whisper_reset_timings(context)

        // Configure VAD if enabled by user and model is available
        let isVADEnabled = UserDefaults.standard.bool(forKey: "IsVADEnabled")
        if allowsVAD, isVADEnabled, let vadModelPath = self.vadModelPath {
            params.vad = true
            params.vad_model_path = (vadModelPath as NSString).utf8String

            var vadParams = whisper_vad_default_params()
            vadParams.threshold = 0.50
            vadParams.min_speech_duration_ms = 250
            vadParams.min_silence_duration_ms = 100
            vadParams.max_speech_duration_s = Float.greatestFiniteMagnitude
            vadParams.speech_pad_ms = 30
            vadParams.samples_overlap = 0.1
            params.vad_params = vadParams
        } else {
            params.vad = false
        }

        if let control {
            params.abort_callback_user_data = Unmanaged.passUnretained(control).toOpaque()
            params.abort_callback = { pointer in
                guard let pointer else { return false }
                return Unmanaged<WhisperDecodeControl>.fromOpaque(pointer).takeUnretainedValue().shouldAbort()
            }
        }
        let success = withExtendedLifetime(control) {
            samples.withUnsafeBufferPointer { buffer in
                whisper_full(context, params, buffer.baseAddress, Int32(buffer.count)) == 0
            }
        }
        if !success && control?.didAbort != true {
            logger.error("❌ Failed to run whisper_full. VAD enabled: \(params.vad, privacy: .public)")
        }

        languageCString = nil
        promptCString = nil

        return success
    }

    /// Request-independent whisper_full settings; language, prompt and VAD are added per request.
    func decodingParameters() -> whisper_full_params {
        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        params.print_realtime = true
        params.print_progress = false
        params.print_timestamps = true
        params.print_special = false
        params.translate = false
        params.n_threads = threadCountOverride ?? Self.defaultThreadCount()
        params.offset_ms = 0
        params.no_context = true
        params.single_segment = false
        params.temperature = 0.2
        return params
    }

    func segmentTexts() -> [String] {
        guard let context = context else { return [] }
        return (0..<whisper_full_n_segments(context)).map { String(cString: whisper_full_get_segment_text(context, $0)) }
    }

    static func createContext(path: String) async throws -> WhisperContext {
        let whisperContext = WhisperContext()
        try await whisperContext.initializeModel(path: path)

        // Load VAD model from bundle resources
        let vadModelPath = await VADModelManager.shared.getModelPath()
        await whisperContext.setVADModelPath(vadModelPath)

        return whisperContext
    }

    private func initializeModel(path: String) throws {
        var params = whisper_context_default_params()
        #if targetEnvironment(simulator)
            params.use_gpu = false
            logger.info("Running on the simulator, using CPU")
        #else
            params.flash_attn = true  // Enable flash attention for Metal
            logger.info("Flash attention enabled for Metal")
        #endif

        let context = whisper_init_from_file_with_params(path, params)
        if let context {
            self.context = context
        } else {
            logger.error("❌ Couldn't load model at \(path, privacy: .public)")
            throw VoiceInkEngineError.modelLoadFailed
        }
    }

    private func setVADModelPath(_ path: String?) {
        self.vadModelPath = path
        if path != nil {
            logger.info("VAD model loaded from bundle resources")
        }
    }

    func releaseResources() {
        if let context = context {
            whisper_free(context)
            self.context = nil
        }
        languageCString = nil
    }

    func setPrompt(_ prompt: String?) {
        self.prompt = prompt
    }

    func setLanguage(_ language: String?) {
        self.language = language
    }

    func setThreadCount(_ count: Int32?) {
        threadCountOverride = count
    }

    static func defaultThreadCount(processorCount: Int = ProcessInfo.processInfo.processorCount) -> Int32 {
        Int32(max(1, min(8, processorCount - 2)))
    }
}

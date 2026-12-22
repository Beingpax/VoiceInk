import Foundation

struct TranscriptionRequestContext {
    let languages: [String]
    let language: String?
    let prompt: String?
    var vocabulary: RecordingVocabulary? = nil
    var isModelComparison = false
    /// The mode's Zoom Polishing choice. Read by the Zoom Scribe batch and streaming paths only.
    var zoomTextPolishingEnabled: Bool = false

    init(languages: [String], model: (any TranscriptionModel)? = nil, zoomTextPolishingEnabled: Bool = false) {
        let selection = model.map { TranscriptionLanguageSupport.validLanguagesOrFallback(languages, for: $0) }
            ?? TranscriptionLanguageSupport.normalizedSelection(languages)
        self.languages = selection
        language = TranscriptionLanguageSupport.recognitionLanguage(for: selection)
        prompt = model == nil || model?.provider == .whisper ? WhisperPrompt.resolvedPrompt(for: selection) : nil
        self.zoomTextPolishingEnabled = zoomTextPolishingEnabled
    }

    static var currentDefaults: TranscriptionRequestContext {
        TranscriptionRequestContext(languages: UserDefaults.standard.selectedTranscriptionLanguages)
    }

    func withVocabulary(_ vocabulary: RecordingVocabulary) -> TranscriptionRequestContext {
        var context = self
        context.vocabulary = vocabulary
        return context
    }

    func scoped(to model: any TranscriptionModel) -> TranscriptionRequestContext {
        let selection = TranscriptionLanguageSupport.validLanguagesOrFallback(languages, for: model)
        let scopedPrompt = model.provider == .whisper
            ? (selection == languages ? prompt : WhisperPrompt.resolvedPrompt(for: selection)) : nil
        var context = TranscriptionRequestContext(languages: selection, prompt: scopedPrompt)
        context.vocabulary = vocabulary
        context.isModelComparison = isModelComparison
        context.zoomTextPolishingEnabled = zoomTextPolishingEnabled
        return context
    }

    private init(languages: [String], prompt: String?) {
        self.languages = languages
        language = TranscriptionLanguageSupport.recognitionLanguage(for: languages)
        self.prompt = prompt
    }
}

/// A protocol defining the interface for a transcription service.
/// This allows for a unified way to handle both local and cloud-based transcription models.
protocol TranscriptionService {
    /// Transcribes the audio from a given file URL.
    ///
    /// - Parameters:
    ///   - audioURL: The URL of the audio file to transcribe.
    ///   - model: The `TranscriptionModel` to use for transcription. This provides context about the provider (local, OpenAI, etc.).
    /// - Returns: The transcribed text as a `String`.
    /// - Throws: An error if the transcription fails.
    func transcribe(audioURL: URL, model: any TranscriptionModel, context: TranscriptionRequestContext) async throws
        -> String
}

extension TranscriptionService {
    func transcribe(audioURL: URL, model: any TranscriptionModel) async throws -> String {
        let context = TranscriptionRequestContext.currentDefaults.scoped(to: model)
        return try await transcribe(audioURL: audioURL, model: model, context: context)
    }
}

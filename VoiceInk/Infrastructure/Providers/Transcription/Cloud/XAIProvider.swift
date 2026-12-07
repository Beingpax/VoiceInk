import Foundation
import LLMkit

struct XAIProvider: CloudProvider {
    let modelProvider: ModelProvider = .xai
    let providerKey: String = "xAI"
    // Norwegian ("nb" in xAI's docs) is left out; the app only knows "no".
    let languageCodes: [String]? = [
        "ar", "bs", "bg", "yue", "ca", "zh", "hr", "cs", "da", "nl",
        "en", "fil", "fi", "fr", "de", "el", "hi", "hu", "id", "it",
        "ja", "ko", "mk", "ms", "fa", "pl", "pt", "ro", "ru", "sk",
        "es", "sv", "th", "tr", "uk", "ur", "vi",
    ]
    let includesAutoDetect: Bool = true

    var models: [CloudModel] {
        [
            CloudModel(
                name: "grok-voice-transcribe-2.0",
                displayName: "Grok Voice Transcribe 2.0",
                description: "xAI's Grok Voice Transcribe 2.0 model with real-time streaming and batch transcription",
                provider: .xai,
                isMultilingual: true,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .xai)
            )
        ]
    }

    func transcribe(
        audioData: Data, fileName: String, apiKey: String, model: String, language: String?,
        customVocabulary: [String], timeout: TimeInterval
    ) async throws -> String {
        return try await XAIClient.transcribe(
            audioData: audioData,
            fileName: fileName,
            apiKey: apiKey,
            language: language,
            format: true,
            customVocabulary: customVocabulary,
            timeout: timeout
        )
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? {
        XAIStreamingProvider(customVocabulary: vocabulary.terms)
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        return await XAIClient.verifyAPIKey(key)
    }
}

import Foundation
import LLMkit

struct SonioxProvider: CloudProvider {
    let modelProvider: ModelProvider = .soniox
    let providerKey: String = "Soniox"
    let languageCodes: [String]? = [
        "af", "sq", "ar", "az", "eu", "be", "bn", "bs", "bg", "ca",
        "zh", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "gl",
        "de", "el", "gu", "he", "hi", "hu", "is", "id", "it", "ja",
        "kn", "kk", "ko", "lv", "lt", "mk", "ms", "ml", "mr", "no",
        "fa", "pl", "pt", "pa", "ro", "ru", "sr", "sk", "sl", "es",
        "su", "sw", "sv", "tl", "ta", "te", "th", "tr", "uk", "ur",
        "uz", "vi", "cy",
    ]
    let includesAutoDetect: Bool = true

    var models: [CloudModel] {
        [
            CloudModel(
                name: "stt-async-v6",
                displayName: "Soniox V6",
                description: "Soniox transcription model v6 with improved dictation accuracy, multilingual recognition, and context handling",
                provider: .soniox,
                isMultilingual: true,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .soniox)
            )
        ]
    }

    func transcribe(
        audioData: Data, fileName: String, apiKey: String, model: String, language: String?,
        customVocabulary: [String], timeout: TimeInterval
    ) async throws -> String {
        return try await SonioxClient.transcribe(
            audioData: audioData,
            fileName: fileName,
            apiKey: apiKey,
            model: model,
            language: language,
            customVocabulary: customVocabulary,
            maxWaitSeconds: timeout,
            timeout: timeout
        )
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? {
        SonioxStreamingProvider(customVocabulary: vocabulary.terms)
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        return await SonioxClient.verifyAPIKey(key)
    }
}

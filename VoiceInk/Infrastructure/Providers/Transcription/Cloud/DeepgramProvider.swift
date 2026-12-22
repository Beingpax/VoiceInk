import Foundation
import LLMkit

struct DeepgramProvider: CloudProvider {
    let modelProvider: ModelProvider = .deepgram
    let providerKey: String = "Deepgram"
    let languageCodes: [String]? = Self.nova3LanguageCodes
    let includesAutoDetect: Bool = true

    /// Nova-3 languages documented by Deepgram for hosted batch and streaming transcription.
    /// `auto` is presented by VoiceInk and translated to Deepgram's `language=multi` mode.
    /// Codes missing from `LanguageDictionary.all` are left out.
    private static let nova3LanguageCodes = [
        "af", "af-ZA", "sq", "am",
        "ar", "ar-AE", "ar-SA", "ar-QA", "ar-KW", "ar-SY", "ar-LB", "ar-PS", "ar-JO", "ar-EG",
        "ar-SD", "ar-TD", "ar-MA", "ar-DZ", "ar-TN", "ar-IQ", "ar-IR",
        "hy", "as", "as-IN", "az", "eu", "be", "bn", "bs", "bg", "ca",
        "zh-HK", "zh", "zh-CN", "zh-Hans", "zh-TW", "zh-Hant",
        "hr", "cs", "cs-CZ", "da", "da-DK", "nl", "en", "en-US", "en-AU", "en-GB", "en-IN", "en-NZ", "et",
        "fi", "nl-BE", "fr", "fr-CA", "gl", "ka", "ka-GE", "de", "de-DE", "de-CH",
        "el", "gu", "gu-IN", "ha", "he", "hi", "hu", "is", "is-IS", "id", "it", "ja", "kn", "kk", "kk-KZ",
        "ko", "ko-KR", "ky", "lv", "lt", "mk", "ms", "ml", "mr", "mn", "ne", "no", "or", "ps", "fa", "pl",
        "pt", "pt-BR", "pt-PT", "pa", "pa-IN", "ro", "ru", "sr", "sd", "si", "sk", "sl", "es", "es-419",
        "sw", "sv", "sv-SE", "tl", "ta", "te", "th", "th-TH", "tr", "tr-TR", "uk", "ur", "uz", "uz-UZ",
        "vi", "cy", "yo", "zu",
    ]

    private static let nova3MedicalLanguageCodes = [
        "en", "en-US", "en-AU", "en-CA", "en-GB", "en-IE", "en-IN", "en-NZ",
    ]

    private static var nova3SupportedLanguages: [String: String] {
        var languages = LanguageDictionary.forCodes(nova3LanguageCodes)
        languages["auto"] = "Auto"
        return languages
    }

    // Medical auto-detect covers 10 languages via `multi`; single-language mode is English only.
    private static var nova3MedicalSupportedLanguages: [String: String] {
        var languages = LanguageDictionary.forCodes(nova3MedicalLanguageCodes)
        languages["auto"] = "Auto"
        return languages
    }

    private static let multilingualModels: Set<String> = ["nova-3", "nova-3-medical"]

    /// Maps auto-detect to Deepgram's `multi` for models that support it.
    static func apiLanguage(model: String, language: String?) -> String? {
        let isAuto = language == nil || language == "auto"
        return isAuto && multilingualModels.contains(model) ? "multi" : language
    }

    var models: [CloudModel] {
        [
            CloudModel(
                name: "nova-3",
                displayName: "Nova 3",
                description: "Deepgram's latest Nova 3 model for fast, accurate transcription",
                provider: .deepgram,
                isMultilingual: true,
                supportsStreaming: true,
                supportedLanguages: Self.nova3SupportedLanguages
            ),
            CloudModel(
                name: "nova-3-medical",
                displayName: "Nova 3 Medical",
                description: "Specialized medical transcription model optimized for clinical environments. English, or auto-detect across 10 languages",
                provider: .deepgram,
                isMultilingual: true,
                supportsStreaming: true,
                supportedLanguages: Self.nova3MedicalSupportedLanguages
            ),
        ]
    }

    func transcribe(
        audioData: Data, fileName: String, apiKey: String, model: String, language: String?,
        customVocabulary: [String], timeout: TimeInterval
    ) async throws -> String {
        let deepgramLanguage = Self.apiLanguage(model: model, language: language)
        return try await DeepgramClient.transcribe(
            audioData: audioData,
            apiKey: apiKey,
            model: model,
            language: deepgramLanguage,
            customVocabulary: Array(customVocabulary.prefix(100)),
            timeout: timeout
        )
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? {
        DeepgramStreamingProvider(customVocabulary: vocabulary.terms)
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        return await DeepgramClient.verifyAPIKey(key)
    }
}

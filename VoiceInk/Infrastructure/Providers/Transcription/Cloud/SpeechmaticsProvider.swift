import Foundation
import LLMkit

struct SpeechmaticsProvider: CloudProvider {
    let modelProvider: ModelProvider = .speechmatics
    let providerKey: String = "Speechmatics"
    let languageCodes: [String]? = [
        "ar", "ba", "eu", "be", "bn", "bg", "yue", "ca", "hr", "cs", "da",
        "nl", "en", "et", "fi", "fr", "gl", "de", "el", "he", "hi",
        "hu", "id", "it", "ja", "ko", "lv", "lt", "ms", "mt", "mr",
        "mn", "no", "fa", "pl", "pt", "ro", "ru", "sk", "sl", "es",
        "sw", "sv", "tl", "ta", "th", "tr", "uk", "ur", "vi", "cy",
        "zh",
    ]
    let includesAutoDetect: Bool = true

    static let melia1ModelName = "speechmatics-melia-1"
    static let maxVocabularyTerms = 1_000

    var models: [CloudModel] {
        [
            CloudModel(
                name: "speechmatics-enhanced",
                displayName: "Speechmatics Enhanced",
                description:
                    "Speechmatics enhanced accuracy transcription with real-time streaming and 50+ language support",
                provider: .speechmatics,
                isMultilingual: true,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .speechmatics)
            ),
            CloudModel(
                name: Self.melia1ModelName,
                displayName: "Speechmatics Melia 1",
                description:
                    "Speechmatics multilingual model (preview) that follows language switches mid-sentence. Recorded audio only; doesn't use your Dictionary yet",
                provider: .speechmatics,
                isMultilingual: true,
                supportedLanguages: ["auto": String(localized: "Auto-detect")]
            ),
        ]
    }

    func transcribe(
        audioData: Data, fileName: String, apiKey: String, model: String, language: String?,
        customVocabulary: [String], timeout: TimeInterval
    ) async throws -> String {
        let isMelia = model == Self.melia1ModelName
        return try await SpeechmaticsClient.transcribe(
            audioData: audioData,
            fileName: fileName,
            apiKey: apiKey,
            // Melia requires "multi" and detects the language per word
            language: isMelia ? "multi" : language,
            operatingPoint: isMelia ? "melia-1" : "enhanced",
            // Melia doesn't support additional_vocab yet
            customVocabulary: isMelia ? [] : Array(customVocabulary.prefix(Self.maxVocabularyTerms)),
            maxWaitSeconds: timeout,
            timeout: timeout
        )
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? {
        SpeechmaticsStreamingProvider(customVocabulary: Array(vocabulary.terms.prefix(Self.maxVocabularyTerms)))
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        return await SpeechmaticsClient.verifyAPIKey(key)
    }
}

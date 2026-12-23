import Foundation
import LLMkit

struct SpeechifyProvider: CloudProvider {
    private static let homerModelName = "homer-1.0"

    let modelProvider: ModelProvider = .speechify
    let providerKey: String = "Speechify"
    let languageCodes: [String]? = ["en"]
    let includesAutoDetect: Bool = false

    var models: [CloudModel] {
        [
            CloudModel(
                name: Self.homerModelName,
                displayName: "Homer 1.0",
                description: "Speechify's fast English model built for dictation",
                provider: .speechify,
                isMultilingual: false,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .speechify)
            )
        ]
    }

    func transcribe(
        audioData: Data, fileName _: String, apiKey: String, model: String, language _: String?,
        customVocabulary: [String], timeout: TimeInterval
    ) async throws -> String {
        try await SpeechifyClient.transcribe(
            audioData: audioData, apiKey: apiKey, model: model, customVocabulary: customVocabulary,
            timeout: timeout)
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? {
        SpeechifyStreamingProvider(customVocabulary: vocabulary.terms)
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        await SpeechifyClient.verifyAPIKey(key, model: Self.homerModelName)
    }
}

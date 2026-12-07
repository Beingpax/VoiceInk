import Foundation
import LLMkit

struct CartesiaProvider: CloudProvider {
    let modelProvider: ModelProvider = .cartesia
    let providerKey: String = "Cartesia"
    let isStreamingOnly: Bool = true
    // Ink 2 auto-detects its languages and rejects a language hint.
    let languageCodes: [String]? = ["auto"]
    let includesAutoDetect: Bool = true

    var models: [CloudModel] {
        [
            CloudModel(
                name: "ink-2",
                displayName: "ink-2",
                description: "Cartesia's fastest streaming speech to text model. Auto-detects English, Spanish, French, Hindi and Japanese.",
                provider: .cartesia,
                isMultilingual: true,
                supportsStreaming: true,
                supportedLanguages: ["auto": String(localized: "Auto-detect")]
            )
        ]
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? {
        CartesiaStreamingProvider(customVocabulary: vocabulary.terms)
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        return await CartesiaStreamingClient.verifyAPIKey(key)
    }
}

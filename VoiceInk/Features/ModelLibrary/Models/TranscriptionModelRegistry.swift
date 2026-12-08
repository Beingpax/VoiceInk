import Foundation

enum TranscriptionModelRegistry {

    static var models: [any TranscriptionModel] {
        let cloudModels: [any TranscriptionModel] = CloudProviderRegistry.allProviders.flatMap { $0.models }
        return predefinedModels + cloudModels + CustomCloudModelManager.shared.customModels
    }

    static func model(forSelectionKey key: String, in models: [any TranscriptionModel]) -> (any TranscriptionModel)? {
        if let model = models.first(where: { $0.selectionKey == key }) {
            return model
        }

        // Removed AssemblyAI and Zoom models use their replacement.
        if let replacement = AssemblyAIProvider.retiredModelReplacements[key]
            ?? ZoomScribeProvider.retiredModelReplacements[key]
        {
            return models.first { $0.selectionKey == replacement }
        }

        // Earlier versions stored OpenRouter by slug and custom models by name.
        // If that old key could identify either, require an explicit selection.
        if let openRouter = models.first(where: { $0.provider == .openRouter && "OpenRouter:\($0.name)" == key }) {
            guard !models.contains(where: { $0.provider == .custom && $0.name == key }) else { return nil }
            return openRouter
        }

        return models.first { $0.name == key && $0.provider != .openRouter }
    }

    private static let predefinedModels: [any TranscriptionModel] = {
        let nonCloudModels: [any TranscriptionModel] = [
            // Native Apple Model
            NativeAppleModel(
                name: "apple-speech",
                displayName: "Apple Speech",
                description: "Uses the native Apple Speech framework for transcription. Requires macOS 26",
                isMultilingualModel: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .nativeApple)
            ),

            // Parakeet Models
            FluidAudioModel(
                name: "parakeet-tdt-0.6b-v2",
                displayName: "Parakeet V2",
                description: "NVIDIA's Parakeet V2 model optimized for lightning-fast English-only transcription",
                size: "474 MB",
                speed: 0.99,
                accuracy: 0.94,
                ramUsage: 0.8,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: "parakeet-tdt-0.6b-v3",
                displayName: "Parakeet V3",
                description: "Parakeet V3 with English and 25 European language support",
                size: "494 MB",
                speed: 0.99,
                accuracy: 0.94,
                ramUsage: 0.8,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: "parakeet-ultra",
                displayName: "Parakeet Ultra",
                description: "Parakeet V3 post-trained by Moondream for more accurate transcription",
                size: "640 MB",
                speed: 0.99,
                accuracy: 0.95,
                ramUsage: 0.8,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: "parakeet-unified-0.6b",
                displayName: "Parakeet Unified",
                description: "English-only Parakeet model with native realtime transcription support",
                size: "1.2 GB",
                speed: 0.99,
                accuracy: 0.95,
                ramUsage: 1.0,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: "nemotron-latin-0.6b",
                displayName: "Nemotron Latin",
                description: "NVIDIA's Nemotron streaming model with Latin language support",
                size: "620 MB",
                speed: 0.99,
                accuracy: 0.92,
                ramUsage: 1.2,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.nemotronLatin
            ),
            FluidAudioModel(
                name: "nemotron-multilingual-0.6b",
                displayName: "Nemotron Multilingual",
                description: "NVIDIA's Nemotron streaming model with multilingual support",
                size: "672 MB",
                speed: 0.99,
                accuracy: 0.90,
                ramUsage: 1.5,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.nemotronMultilingual
            ),
            FluidAudioModel(
                name: "cohere-transcribe-2.0-nano",
                displayName: "Cohere Transcribe 2.0 Nano",
                description: "Compact multilingual Cohere model with automatic language detection",
                size: "530 MB",
                speed: 0.85,
                accuracy: 0.95,
                ramUsage: 0.8,
                supportsStreaming: false,
                supportedLanguages: LanguageDictionary.cohereTranscribeNano
            ),

            TranscribeCppModel(
                name: "cohere-transcribe",
                displayName: "Cohere Transcribe",
                description: "Accurate multilingual transcription that runs privately on your Mac",
                size: "1.56 GB",
                speed: 0.75,
                accuracy: 0.95,
                ramUsage: 2.5,
                publisher: "Cohere",
                supportedLanguages: LanguageDictionary.cohereTranscribe
            ),
            TranscribeCppModel(
                name: "sensevoice-small",
                displayName: "SenseVoice Small",
                description: "Fast CJK and English transcription that runs privately on your Mac",
                size: "241 MB",
                speed: 0.99,
                accuracy: 0.92,
                ramUsage: 0.5,
                publisher: "FunAudioLLM / Alibaba",
                supportedLanguages: LanguageDictionary.senseVoiceSmall
            ),

            // Local Models
            WhisperModel(
                name: "ggml-tiny",
                displayName: "Tiny",
                size: "75 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Tiny model, fastest, least accurate",
                speed: 0.95,
                accuracy: 0.6,
                ramUsage: 0.3
            ),
            WhisperModel(
                name: "ggml-tiny.en",
                displayName: "Tiny (English)",
                size: "75 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .whisper),
                description: "Tiny model optimized for English, fastest, least accurate",
                speed: 0.95,
                accuracy: 0.65,
                ramUsage: 0.3
            ),
            WhisperModel(
                name: "ggml-base",
                displayName: "Base",
                size: "142 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Base model, good balance between speed and accuracy, supports multiple languages",
                speed: 0.85,
                accuracy: 0.72,
                ramUsage: 0.5
            ),
            WhisperModel(
                name: "ggml-base.en",
                displayName: "Base (English)",
                size: "142 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .whisper),
                description: "Base model optimized for English, good balance between speed and accuracy",
                speed: 0.85,
                accuracy: 0.75,
                ramUsage: 0.5
            ),
            WhisperModel(
                name: "ggml-large-v2",
                displayName: "Large v2",
                size: "2.9 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v2, slower than Medium but more accurate",
                speed: 0.3,
                accuracy: 0.95,
                ramUsage: 3.8
            ),
            WhisperModel(
                name: "ggml-large-v3",
                displayName: "Large v3",
                size: "2.9 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v3, very slow but most accurate",
                speed: 0.3,
                accuracy: 0.95,
                ramUsage: 3.9
            ),
            WhisperModel(
                name: "ggml-large-v3-turbo",
                displayName: "Large v3 Turbo",
                size: "1.5 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v3 Turbo, faster than v3 with similar accuracy",
                speed: 0.75,
                accuracy: 0.94,
                ramUsage: 1.8
            ),
            WhisperModel(
                name: "ggml-large-v3-turbo-q5_0",
                displayName: "Large v3 Turbo (Quantized)",
                size: "547 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Quantized version of Large v3 Turbo, faster with slightly lower accuracy",
                speed: 0.75,
                accuracy: 0.94,
                ramUsage: 1.0
            ),
        ]

        return nonCloudModels
    }()
}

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

            TranscribeCppModel(
                name: "cohere-transcribe-2.0",
                displayName: "Cohere Transcribe 2",
                description: "Cohere's most accurate model. 14 languages with auto-detect and real-time",
                size: "1.40 GB",
                speed: 0.85,
                accuracy: 0.97,
                ramUsage: 1.8,
                publisher: "Cohere",
                supportedLanguages: LanguageDictionary.cohereTranscribe2,
                supportsStreaming: true
            ),
            TranscribeCppModel(
                name: "cohere-transcribe-2.0-nano",
                displayName: "Cohere Transcribe 2 Nano",
                description: "Compact Cohere Transcribe 2. About 3x faster, slightly less accurate",
                size: "335 MB",
                speed: 0.97,
                accuracy: 0.95,
                ramUsage: 0.6,
                publisher: "Cohere",
                supportedLanguages: LanguageDictionary.cohereTranscribe2,
                supportsStreaming: true
            ),
            TranscribeCppModel(
                name: "cohere-transcribe",
                displayName: "Cohere Transcribe",
                description: "Previous Cohere model for 14 languages. No auto-detect or real-time",
                size: "1.56 GB",
                speed: 0.75,
                accuracy: 0.95,
                ramUsage: 2.5,
                publisher: "Cohere",
                supportedLanguages: LanguageDictionary.cohereTranscribe
            ),
            TranscribeCppModel(
                name: "gigaam-multilingual-v2",
                displayName: "GigaAM Multilingual",
                description: "Sber's model for Russian and 20 more languages, including Central Asian and Caucasus languages",
                size: "465 MB",
                speed: 0.95,
                accuracy: 0.93,
                ramUsage: 0.6,
                publisher: "Sber",
                supportedLanguages: LanguageDictionary.gigaAMMultilingual
            ),
            TranscribeCppModel(
                name: "granite-speech-5.0-turboctc",
                displayName: "Granite Speech 5.0",
                description: "IBM's English-only model. Extremely fast, with excellent English accuracy",
                size: "279 MB",
                speed: 0.99,
                accuracy: 0.96,
                ramUsage: 0.4,
                publisher: "IBM",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .transcribeCpp)
            ),
            TranscribeCppModel(
                name: "sensevoice-small",
                displayName: "SenseVoice Small",
                description: "Fast CJK and English transcription that runs privately on your Mac",
                size: "253 MB",
                speed: 0.99,
                accuracy: 0.92,
                ramUsage: 0.5,
                publisher: "FunAudioLLM / Alibaba",
                supportedLanguages: LanguageDictionary.senseVoiceSmall
            ),
            TranscribeCppModel(
                name: "qwen3-asr-1.7b",
                displayName: "Qwen3-ASR 1.7B",
                description: "Alibaba's Qwen model for 30 languages with auto-detect. No real-time",
                size: "1.32 GB",
                speed: 0.75,
                accuracy: 0.95,
                ramUsage: 1.8,
                publisher: "Qwen / Alibaba",
                supportedLanguages: LanguageDictionary.qwen3ASR
            ),
            TranscribeCppModel(
                name: "qwen3-asr-0.6b",
                displayName: "Qwen3-ASR 0.6B",
                description: "Compact Qwen3-ASR. About 2x faster, less accurate",
                size: "590 MB",
                speed: 0.88,
                accuracy: 0.92,
                ramUsage: 0.8,
                publisher: "Qwen / Alibaba",
                supportedLanguages: LanguageDictionary.qwen3ASR
            ),
        ]

        // Telegram TinyASR, one entry per language pack
        let tinyASRModels: [any TranscriptionModel] = TinyASRModelCatalog.models

        let whisperModels: [any TranscriptionModel] = [
            // Local Models
            WhisperModel(
                name: "ggml-tiny",
                displayName: "Tiny",
                size: "78 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Tiny model, fastest, least accurate",
                speed: 0.95,
                accuracy: 0.6,
                ramUsage: 0.3
            ),
            WhisperModel(
                name: "ggml-tiny.en",
                displayName: "Tiny (English)",
                size: "78 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .whisper),
                description: "Tiny model optimized for English, fastest, least accurate",
                speed: 0.95,
                accuracy: 0.65,
                ramUsage: 0.3
            ),
            WhisperModel(
                name: "ggml-base",
                displayName: "Base",
                size: "148 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Base model, good balance between speed and accuracy, supports multiple languages",
                speed: 0.85,
                accuracy: 0.72,
                ramUsage: 0.5
            ),
            WhisperModel(
                name: "ggml-base.en",
                displayName: "Base (English)",
                size: "148 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .whisper),
                description: "Base model optimized for English, good balance between speed and accuracy",
                speed: 0.85,
                accuracy: 0.75,
                ramUsage: 0.5
            ),
            WhisperModel(
                name: "ggml-large-v2",
                displayName: "Large v2",
                size: "3.1 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v2, slower than Medium but more accurate",
                speed: 0.3,
                accuracy: 0.95,
                ramUsage: 3.8
            ),
            WhisperModel(
                name: "ggml-large-v3",
                displayName: "Large v3",
                size: "3.1 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v3, very slow but most accurate",
                speed: 0.3,
                accuracy: 0.95,
                ramUsage: 3.9
            ),
            WhisperModel(
                name: "ggml-large-v3-turbo",
                displayName: "Large v3 Turbo",
                size: "1.62 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v3 Turbo, faster than v3 with similar accuracy",
                speed: 0.75,
                accuracy: 0.94,
                ramUsage: 1.8
            ),
            WhisperModel(
                name: "ggml-large-v3-turbo-q5_0",
                displayName: "Large v3 Turbo (Quantized)",
                size: "574 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Quantized version of Large v3 Turbo, faster with slightly lower accuracy",
                speed: 0.75,
                accuracy: 0.94,
                ramUsage: 1.0
            ),
        ]

        return nonCloudModels + tinyASRModels + whisperModels
    }()
}

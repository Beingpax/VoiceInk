import Foundation
import LLMkit

enum CloudTranscriptionError: Error, LocalizedError {
    case unsupportedProvider
    case unsupportedModel(String)
    case missingAPIKey
    case invalidAPIKey
    case audioFileNotFound
    case apiRequestFailed(statusCode: Int, message: String)
    case networkError(Error)
    case noTranscriptionReturned
    case dataEncodingError

    var errorDescription: String? {
        switch self {
        case .unsupportedProvider:
            return String(localized: "The model provider is not supported by this service.")
        case .unsupportedModel(let model):
            return String(format: String(localized: "The selected model is not supported: %@"), model)
        case .missingAPIKey:
            return String(localized: "API key for this service is missing. Please configure it in the settings.")
        case .invalidAPIKey:
            return String(localized: "The provided API key is invalid.")
        case .audioFileNotFound:
            return String(localized: "The audio file to transcribe could not be found.")
        case .apiRequestFailed(let statusCode, let message):
            return String(
                format: String(localized: "The API request failed with status code %lld: %@"), Int64(statusCode),
                message)
        case .networkError(let error):
            return String(format: String(localized: "A network error occurred: %@"), error.localizedDescription)
        case .noTranscriptionReturned:
            return String(localized: "The API returned an empty or invalid response.")
        case .dataEncodingError:
            return String(localized: "Failed to encode the request body.")
        }
    }
}

class CloudTranscriptionService: TranscriptionService {
    private lazy var openAICompatibleService = OpenAICompatibleTranscriptionService()

    func transcribe(audioURL: URL, model: any TranscriptionModel, context: TranscriptionRequestContext) async throws
        -> String
    {
        try Task.checkCancellation()
        let audioData = try loadAudioData(from: audioURL)
        let fileName = audioURL.lastPathComponent
        let language = selectedLanguage(from: context)
        let timeout = CloudTranscriptionSettings.timeout

        do {
            if model.provider == .custom {
                guard let customModel = model as? CustomCloudModel else {
                    throw CloudTranscriptionError.unsupportedProvider
                }
                return try await openAICompatibleService.transcribe(
                    audioURL: audioURL, model: customModel, context: context, timeout: timeout)
            }

            guard let cloudProvider = CloudProviderRegistry.provider(for: model.provider) else {
                throw CloudTranscriptionError.unsupportedProvider
            }
            let apiKey = try requireAPIKey(forProvider: cloudProvider.providerKey)
            let customVocabulary: [String]
            #if OKLABS
            if let elevenLabs = cloudProvider as? ElevenLabsProvider {
                let keyterms = context.vocabulary?.savedTerms ?? []
                if let noVerbatim = context.scribeBatchNoVerbatim {
                    return try await elevenLabs.transcribeFallback(
                        audioData: audioData, fileName: fileName, apiKey: apiKey, model: model.name, language: language,
                        customVocabulary: keyterms, noVerbatim: noVerbatim, timeout: timeout
                    )
                }
                customVocabulary = Keyterms.limit(keyterms, limits: .batch).terms
            } else {
                customVocabulary = context.vocabulary?.terms ?? []
            }
            #else
            customVocabulary = context.vocabulary?.terms ?? []
            #endif
            return try await ZoomScribeRequestOptions.$textPolishingRequested.withValue(
                context.zoomTextPolishingEnabled
            ) {
                try await cloudProvider.transcribe(
                    audioData: audioData,
                    fileName: fileName,
                    apiKey: apiKey,
                    model: model.name,
                    language: language,
                    customVocabulary: customVocabulary,
                    timeout: timeout
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as CloudTranscriptionError {
            throw error
        } catch let error as LLMKitError {
            try Task.checkCancellation()
            throw mapLLMKitError(error)
        } catch {
            try Task.checkCancellation()
            throw CloudTranscriptionError.networkError(error)
        }
    }

    // MARK: - Helpers

    private func loadAudioData(from url: URL) throws -> Data {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CloudTranscriptionError.audioFileNotFound
        }
        return try Data(contentsOf: url)
    }

    private func requireAPIKey(forProvider provider: String) throws -> String {
        guard let apiKey = APIKeyManager.shared.getAPIKey(forProvider: provider), !apiKey.isEmpty else {
            throw CloudTranscriptionError.missingAPIKey
        }
        return apiKey
    }

    private func selectedLanguage(from context: TranscriptionRequestContext) -> String? {
        let lang = context.language ?? "auto"
        return (lang == "auto" || lang.isEmpty) ? nil : lang
    }

    private func mapLLMKitError(_ error: LLMKitError) -> CloudTranscriptionError {
        switch error {
        case .missingAPIKey:
            return .missingAPIKey
        case .httpError(let statusCode, let message):
            return .apiRequestFailed(statusCode: statusCode, message: message)
        case .noResultReturned:
            return .noTranscriptionReturned
        case .encodingError:
            return .dataEncodingError
        case .networkError(let detail):
            return .networkError(NSError(domain: "LLMkit", code: -1, userInfo: [NSLocalizedDescriptionKey: detail]))
        case .invalidURL, .decodingError, .timeout:
            return .networkError(error)
        case .unsupportedModel(let model):
            return .unsupportedModel(model)
        }
    }
}

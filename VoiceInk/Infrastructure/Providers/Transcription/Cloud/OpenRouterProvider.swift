import CryptoKit
import Foundation
import LLMkit

/// Shared persistence for OpenRouter's separate text and speech-to-text catalogs.
final class OpenRouterCatalogStore: @unchecked Sendable {
    enum Kind: String {
        case enhancement = "openRouterModelCatalog"
        case transcription = "openRouterTranscriptionModelCatalog"
    }

    static let shared = OpenRouterCatalogStore()

    private let lock = NSLock()
    private let defaults = UserDefaults.standard
    private var catalogs: [Kind: [OpenRouterModel]] = [:]

    private init() {
        for kind in [Kind.enhancement, .transcription] {
            guard let data = defaults.data(forKey: kind.rawValue),
                let models = try? JSONDecoder().decode([OpenRouterModel].self, from: data)
            else { continue }
            catalogs[kind] = models
        }
    }

    func models(for kind: Kind) -> [OpenRouterModel]? {
        lock.lock()
        defer { lock.unlock() }
        return catalogs[kind]
    }

    func save(_ models: [OpenRouterModel], for kind: Kind) throws {
        let data = try JSONEncoder().encode(models)
        defaults.set(data, forKey: kind.rawValue)
        lock.lock()
        catalogs[kind] = models
        lock.unlock()
    }

    var legacyEnhancementModelIDs: [String] {
        defaults.array(forKey: "openRouterModels") as? [String] ?? []
    }

    func saveLegacyEnhancementModelIDs(_ ids: [String]) {
        defaults.set(ids, forKey: "openRouterModels")
    }
}

enum OpenRouterTranscriptionCatalog {
    static var models: [OpenRouterModel] {
        OpenRouterCatalogStore.shared.models(for: .transcription) ?? []
    }

    static func model(for id: String) -> OpenRouterModel? {
        models.first { $0.id == id }
    }

    /// True when cached transcription models predate per-model capability metadata.
    static var needsCapabilityRefresh: Bool {
        let cached = models
        return !cached.isEmpty && cached.allSatisfy { $0.transcription == nil }
    }

    @MainActor
    static func refresh() async throws {
        try await refresh(timeout: 15)
    }

    static func refresh(timeout: TimeInterval) async throws {
        let catalog = try await OpenRouterClient.fetchTranscriptionModelCatalog(timeout: timeout)
        guard !catalog.isEmpty else { throw LLMKitError.noResultReturned }
        try OpenRouterCatalogStore.shared.save(catalog, for: .transcription)
    }

    static func refreshCapabilitiesIfNeeded(timeout: TimeInterval = 5) async throws {
        guard needsCapabilityRefresh else { return }
        try Task.checkCancellation()
        do {
            try await refresh(timeout: timeout)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as NSError where error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled {
            throw CancellationError()
        } catch {
            // Keep the cached catalog on ordinary refresh failures so transcription still proceeds.
        }
    }
}

struct OpenRouterProvider: CloudProvider {
    let modelProvider: ModelProvider = .openRouter
    let providerKey = "OpenRouter"
    let languageCodes: [String]? = ["auto"]
    let includesAutoDetect = true

    var models: [CloudModel] {
        OpenRouterTranscriptionCatalog.models.map { model in
            CloudModel(
                id: stableID(for: model.id),
                name: model.id,
                displayName: model.name ?? model.id,
                description: String(localized: "OpenRouter speech-to-text model"),
                provider: .openRouter,
                isMultilingual: true,
                supportedLanguages: ["auto": String(localized: "Auto-detect")]
            )
        }
    }

    enum VocabularyMode: Equatable {
        case none
        case keyterms(maxItems: Int?)
        case prompt
    }

    func transcribe(
        audioData: Data, fileName: String, apiKey: String, model: String, language: String?,
        customVocabulary: [String], timeout: TimeInterval
    ) async throws -> String {
        if !customVocabulary.isEmpty {
            try await OpenRouterTranscriptionCatalog.refreshCapabilitiesIfNeeded(timeout: min(timeout, 5))
        }

        let capabilities = OpenRouterTranscriptionCatalog.model(for: model)?.transcription
        switch Self.vocabularyMode(
            supportsKeyterms: capabilities?.supportsKeyterms == true,
            maxKeyterms: capabilities?.maxKeyterms,
            terms: customVocabulary
        ) {
        case .none:
            return try await OpenRouterTranscriptionClient.transcribe(
                audioData: audioData,
                fileName: fileName,
                apiKey: apiKey,
                model: model,
                language: language,
                timeout: timeout
            )
        case .keyterms(let maxItems):
            let keyterms = OpenRouterTranscriptionClient.normalizedKeyterms(customVocabulary, maxItems: maxItems)
            do {
                return try await OpenRouterTranscriptionClient.transcribe(
                    audioData: audioData,
                    fileName: fileName,
                    apiKey: apiKey,
                    model: model,
                    language: language,
                    keyterms: keyterms,
                    maxKeyterms: maxItems,
                    timeout: timeout
                )
            } catch let error where Self.shouldRetryWithoutKeyterms(after: error, sentKeyterms: !keyterms.isEmpty) {
                return try await OpenRouterTranscriptionClient.transcribe(
                    audioData: audioData,
                    fileName: fileName,
                    apiKey: apiKey,
                    model: model,
                    language: language,
                    timeout: timeout
                )
            }
        case .prompt:
            return try await OpenRouterTranscriptionClient.transcribe(
                audioData: audioData,
                fileName: fileName,
                apiKey: apiKey,
                model: model,
                language: language,
                prompt: Self.vocabularyPrompt(from: customVocabulary),
                timeout: timeout
            )
        }
    }

    static func vocabularyMode(supportsKeyterms: Bool, maxKeyterms: Int?, terms: [String]) -> VocabularyMode {
        guard terms.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return .none
        }
        return supportsKeyterms ? .keyterms(maxItems: maxKeyterms) : .prompt
    }

    /// Non-keyterms models that honor `prompt` on OpenRouter (notably `openai/whisper-large-v3`
    /// and `openai/whisper-large-v3-turbo`) route through Groq/Together, where Groq's 896 UTF-8
    /// byte prompt cap still applies and rejects larger prompts with HTTP 400.
    static func vocabularyPrompt(from terms: [String]) -> String? {
        let trimmed = terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return GroqProvider.vocabularyPrompt(from: trimmed)
    }

    /// OpenRouter returns HTTP 400 when `keyterms[]` is rejected by the routed endpoint or provider.
    /// Retrying once without keyterms keeps transcription working if routing or provider rules change.
    static func shouldRetryWithoutKeyterms(after error: Error, sentKeyterms: Bool) -> Bool {
        guard sentKeyterms,
              let llmError = error as? LLMKitError,
              case .httpError(let statusCode, _) = llmError
        else { return false }
        return shouldRetryWithoutKeyterms(statusCode: statusCode, sentKeyterms: true)
    }

    static func shouldRetryWithoutKeyterms(statusCode: Int, sentKeyterms: Bool) -> Bool {
        sentKeyterms && statusCode == 400
    }

    func makeStreamingProvider(vocabulary: RecordingVocabulary) -> (any StreamingTranscriptionProvider)? { nil }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        await OpenRouterClient.verifyAPIKey(key)
    }

    private func stableID(for slug: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data("OpenRouter:\(slug)".utf8)))
        return UUID(uuid: (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        ))
    }
}

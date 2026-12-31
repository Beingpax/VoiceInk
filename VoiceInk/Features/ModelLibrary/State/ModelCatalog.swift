import AppKit
import SwiftUI

// MARK: - Filters

/// The selected catalog category. A nil selection shows all categories.
enum ModelCatalogScope: String, CaseIterable, Identifiable {
    case local
    case cloud
    case transcription
    case enhancement
    case custom

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .local: return "Local"
        case .cloud: return "Cloud"
        case .transcription: return "Transcription"
        case .enhancement: return "Enhancement"
        case .custom: return "Custom"
        }
    }
}

// MARK: - Items

enum ModelCatalogItem: Identifiable {
    case localModel(any TranscriptionModel)
    case refine(VoiceInkRefineModel)
    case ollama
    case localCLI
    case provider(ProviderDescriptor)
    case customTranscription(CustomCloudModel)
    case customEnhancement(CustomAIProviderConfig)

    static func localModelID(named name: String) -> String {
        "local:\(name)"
    }

    var id: String {
        switch self {
        case .localModel(let model): return Self.localModelID(named: model.name)
        case .refine(let model): return "refine:\(model.id)"
        case .ollama: return "ollama"
        case .localCLI: return "local-cli"
        case .provider(let descriptor): return "provider:\(descriptor.id)"
        case .customTranscription(let model): return "custom-transcription:\(model.id.uuidString)"
        case .customEnhancement(let provider): return "custom-enhancement:\(provider.id.uuidString)"
        }
    }
}

extension ModelCatalogItem {
    var place: ModelCatalogScope {
        switch self {
        case .localModel, .refine, .ollama, .localCLI: return .local
        case .provider: return .cloud
        case .customTranscription, .customEnhancement: return .custom
        }
    }

    var purposes: Set<ModelCatalogScope> {
        switch self {
        case .localModel, .customTranscription:
            return [.transcription]
        case .refine, .ollama, .localCLI, .customEnhancement:
            return [.enhancement]
        case .provider(let descriptor):
            var purposes: Set<ModelCatalogScope> = []
            if descriptor.hasTranscription { purposes.insert(.transcription) }
            if descriptor.hasEnhancement { purposes.insert(.enhancement) }
            return purposes
        }
    }

    func matches(_ scope: ModelCatalogScope?) -> Bool {
        guard let scope else { return true }
        return place == scope || purposes.contains(scope)
    }
}

struct ModelCatalogSection: Identifiable {
    enum AddAction {
        case transcription
        case enhancement
    }

    /// The on-device transcription models, the only section that collapses to recommended models.
    static let localTranscriptionID = "local"

    let id: String
    let title: LocalizedStringKey
    let items: [ModelCatalogItem]
    var addAction: AddAction?
    var hiddenCount = 0
    var isExpandable = false
}

// MARK: - Local model metadata

enum RecommendedLocalModels {
    /// Shown first in the local list, in this order; the rest sit behind "Show All".
    static let orderedNames = [
        "parakeet-ultra",
        "cohere-transcribe-2.0",
        "cohere-transcribe-2.0-nano",
        "sensevoice-small",
        "ggml-large-v3-turbo",
    ]

    static let names = Set(orderedNames)

    /// The local transcription models that get the recommended seal.
    static let sealed: Set<String> = ["parakeet-ultra", "cohere-transcribe-2.0-nano", "cohere-transcribe-2.0"]

    static func sortedFirst(_ items: [ModelCatalogItem]) -> [ModelCatalogItem] {
        func rank(_ item: ModelCatalogItem) -> Int {
            guard case .localModel(let model) = item else { return orderedNames.count }
            return orderedNames.firstIndex(of: model.name) ?? orderedNames.count
        }
        return items.enumerated()
            .sorted { lhs, rhs in
                let left = rank(lhs.element)
                let right = rank(rhs.element)
                return left != right ? left < right : lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}

enum CatalogIcon {
    case asset(String)
    case symbol(String)
    case appIcon
}

enum LocalModelFamily {
    case parakeet
    case nemotron
    case whisper
    case transcribeCpp(publisher: String)
    case tinyASR
    case apple
    case imported
    case refine

    init(model: any TranscriptionModel) {
        switch model {
        case let model as FluidAudioModel:
            self = model.name.hasPrefix("nemotron") ? .nemotron : .parakeet
        case let model as TranscribeCppModel:
            self = .transcribeCpp(publisher: model.publisher)
        case is TinyASRModel:
            self = .tinyASR
        case is NativeAppleModel:
            self = .apple
        case is ImportedWhisperModel:
            self = .imported
        default:
            self = .whisper
        }
    }

    var publisher: String {
        switch self {
        case .parakeet: return "NVIDIA · FluidAudio"
        case .nemotron: return "NVIDIA"
        case .whisper: return "OpenAI · whisper.cpp"
        case .transcribeCpp(let publisher): return publisher
        case .tinyASR: return "Telegram"
        case .apple: return String(localized: "Built into macOS")
        case .imported: return String(localized: "Imported Whisper model")
        case .refine: return "VoiceInk"
        }
    }

    var icon: CatalogIcon {
        switch self {
        case .parakeet, .nemotron: return .asset("nvidia-logo")
        case .whisper, .imported: return .asset("provider-openai")
        case .transcribeCpp(let publisher):
            if publisher.hasPrefix("Cohere") { return .asset("provider-cohere") }
            if publisher.contains("Alibaba") { return .asset("provider-alibaba") }
            if publisher == "IBM" { return .asset("provider-ibm") }
            if publisher == "Sber" { return .asset("provider-sber") }
            return .symbol("waveform")
        case .tinyASR: return .asset("provider-telegram")
        case .apple: return .symbol("apple.logo")
        case .refine: return .appIcon
        }
    }

    var engineName: String {
        switch self {
        case .parakeet, .nemotron: return "FluidAudio"
        case .whisper, .imported: return "whisper.cpp"
        case .transcribeCpp: return "transcribe.cpp"
        case .tinyASR: return "tinyasr"
        case .apple: return "Apple Speech"
        case .refine: return "MLX"
        }
    }

    var hue: Double {
        switch self {
        case .parakeet: return 150
        case .nemotron: return 78
        case .whisper: return 204
        case .transcribeCpp(let publisher):
            if publisher.hasPrefix("Cohere") { return 326 }
            if publisher == "IBM" { return 218 }
            return publisher.contains("Alibaba") ? 26 : 120
        case .tinyASR: return 199
        case .apple: return 228
        case .imported: return 292
        case .refine: return 266
        }
    }
}

struct LocalModelSpecs {
    let sizeText: String?
    let sizeInMB: Double?
    let ramInGB: Double?

    /// gpuBundle sizes a Cohere model by its GPU build when that's the engine shown.
    init(model: any TranscriptionModel, importedFileURL: URL? = nil, gpuBundle: CohereMetalBundle? = nil) {
        switch model {
        case let model as WhisperModel:
            self.init(registrySize: model.size, ram: model.ramUsage)
        case let model as FluidAudioModel:
            self.init(registrySize: model.size, ram: model.ramUsage)
        case let model as TranscribeCppModel:
            if let bundle = gpuBundle {
                let megabytes = Double(bundle.totalSize) / 1_000_000
                self.init(
                    sizeText: ByteCountFormatter.string(fromByteCount: bundle.totalSize, countStyle: .file),
                    sizeInMB: megabytes,
                    ramInGB: model.ramUsage
                )
            } else {
                self.init(registrySize: model.size, ram: model.ramUsage)
            }
        case let model as TinyASRModel:
            self.init(registrySize: model.size, ram: model.ramUsage)
        default:
            let bytes = importedFileURL.flatMap(Self.fileSize(at:))
            self.init(
                sizeText: bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
                sizeInMB: bytes.map { Double($0) / 1_000_000 },
                ramInGB: nil
            )
        }
    }

    private init(registrySize: String, ram: Double) {
        self.init(sizeText: registrySize, sizeInMB: Self.megabytes(from: registrySize), ramInGB: ram)
    }

    private init(sizeText: String?, sizeInMB: Double?, ramInGB: Double?) {
        self.sizeText = sizeText
        self.sizeInMB = sizeInMB
        self.ramInGB = ramInGB
    }

    static func refine(_ model: VoiceInkRefineModel) -> LocalModelSpecs {
        let bytes = model.totalBytes
        return LocalModelSpecs(
            sizeText: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file),
            sizeInMB: Double(bytes) / 1_000_000,
            ramInGB: model.peakMemoryGB
        )
    }

    static func megabytes(from size: String) -> Double? {
        let parts = size.split(separator: " ")
        guard parts.count == 2, let value = Double(parts[0]) else { return nil }
        switch parts[1].uppercased() {
        case "GB": return value * 1_000
        case "MB": return value
        case "KB": return value / 1_000
        default: return nil
        }
    }

    private static func fileSize(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize.map(Int64.init)
    }
}

extension TranscriptionModel {
    var catalogLanguageLabel: String {
        guard isMultilingualModel else { return String(localized: "English") }
        let count = supportedLanguages.keys.filter { $0 != "auto" }.count
        guard count > 1 else { return String(localized: "Multilingual") }
        return String(localized: "\(count) languages")
    }
}

// MARK: - Install state across local engines

enum LocalModelInstallState: Equatable {
    case builtIn
    case notDownloaded
    case downloading(progress: Double, isIndeterminate: Bool)
    case optimizing
    case downloaded
    case unavailable(String)

    var isDownloaded: Bool {
        switch self {
        case .downloaded, .optimizing: return true
        default: return false
        }
    }
}

@MainActor
struct LocalModelController {
    let whisperModelManager: WhisperModelManager
    let fluidAudioModelManager: FluidAudioModelManager
    let transcribeCppModelManager: TranscribeCppModelManager
    let tinyASRModelManager: TinyASRModelManager
    let warmupCoordinator: WhisperModelWarmupCoordinator

    func state(for model: any TranscriptionModel) -> LocalModelInstallState {
        switch model {
        case is NativeAppleModel:
            return .builtIn
        case let model as FluidAudioModel:
            if let status = fluidAudioModelManager.downloadStatus(for: model) {
                return .downloading(progress: status.fractionCompleted, isIndeterminate: status.isIndeterminate)
            }
            return fluidAudioModelManager.isFluidAudioModelDownloaded(model) ? .downloaded : .notDownloaded
        case let model as TranscribeCppModel:
            if let status = transcribeCppModelManager.downloadStatus(for: model) {
                return .downloading(progress: status.fractionCompleted, isIndeterminate: status.isIndeterminate)
            }
            if transcribeCppModelManager.isModelDownloading(model) {
                return .downloading(progress: 0, isIndeterminate: true)
            }
            return transcribeCppModelManager.isModelDownloaded(model) ? .downloaded : .notDownloaded
        case let model as TinyASRModel:
            if let status = tinyASRModelManager.downloadStatus(for: model) {
                return .downloading(progress: status.fractionCompleted, isIndeterminate: status.isIndeterminate)
            }
            if tinyASRModelManager.isModelDownloading(model) {
                return .downloading(progress: 0, isIndeterminate: true)
            }
            return tinyASRModelManager.isModelDownloaded(model) ? .downloaded : .notDownloaded
        case let model as WhisperModel:
            if whisperModelManager.isDownloading(modelNamed: model.name) {
                return .downloading(
                    progress: whisperModelManager.downloadFraction(modelNamed: model.name), isIndeterminate: false)
            }
            if warmupCoordinator.isWarming(modelNamed: model.name) {
                return .optimizing
            }
            return whisperFile(named: model.name) != nil ? .downloaded : .notDownloaded
        case is ImportedWhisperModel:
            return .downloaded
        default:
            return .notDownloaded
        }
    }

    func refineState(for model: VoiceInkRefineModel) -> LocalModelInstallState {
        let refineService = VoiceInkRefineService.service(for: model)
        guard refineService.availability == .available else {
            return .unavailable(refineService.unavailableDescription ?? "")
        }
        if refineService.isDownloading {
            return .downloading(
                progress: refineService.downloadProgress,
                isIndeterminate: refineService.isFinalizingDownload
            )
        }
        return refineService.isDownloaded ? .downloaded : .notDownloaded
    }

    func whisperFile(named name: String) -> WhisperModelFile? {
        whisperModelManager.availableModels.first { $0.name == name }
    }

    func fileURL(for model: any TranscriptionModel) -> URL? {
        switch model {
        case is WhisperModel, is ImportedWhisperModel:
            return whisperFile(named: model.name)?.url
        default:
            return nil
        }
    }

    func specs(for model: any TranscriptionModel) -> LocalModelSpecs {
        LocalModelSpecs(
            model: model,
            importedFileURL: model is ImportedWhisperModel ? fileURL(for: model) : nil,
            gpuBundle: (model as? TranscribeCppModel).flatMap(transcribeCppModelManager.displayedGPUBundle(for:))
        )
    }

    // MARK: Actions

    func download(_ model: any TranscriptionModel) {
        switch model {
        case let model as WhisperModel: whisperModelManager.startDownload(model)
        case let model as FluidAudioModel: fluidAudioModelManager.startDownload(model)
        case let model as TranscribeCppModel: transcribeCppModelManager.startDownload(model)
        case let model as TinyASRModel: tinyASRModelManager.startDownload(model)
        default: break
        }
    }

    func cancelDownload(_ model: any TranscriptionModel) {
        switch model {
        case let model as WhisperModel: whisperModelManager.cancelDownload(model)
        case let model as FluidAudioModel: fluidAudioModelManager.cancelDownload(model)
        case let model as TranscribeCppModel: transcribeCppModelManager.cancelDownload(model)
        case let model as TinyASRModel: tinyASRModelManager.cancelDownload(model)
        default: break
        }
    }

    func delete(_ model: any TranscriptionModel) async {
        switch model {
        case let model as FluidAudioModel:
            fluidAudioModelManager.deleteFluidAudioModel(model)
        case let model as TranscribeCppModel:
            transcribeCppModelManager.deleteModel(model)
        case let model as TinyASRModel:
            tinyASRModelManager.deleteModel(model)
        default:
            if let file = whisperFile(named: model.name) {
                await whisperModelManager.deleteModel(file)
            }
        }
    }

    func showInFinder(_ model: any TranscriptionModel) {
        switch model {
        case let model as FluidAudioModel:
            fluidAudioModelManager.showFluidAudioModelInFinder(model)
        case let model as TranscribeCppModel:
            transcribeCppModelManager.showModelInFinder(model)
        case let model as TinyASRModel:
            tinyASRModelManager.showModelInFinder(model)
        default:
            if let url = fileURL(for: model) {
                NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
            }
        }
    }

    func showRefineInFinder(_ model: VoiceInkRefineModel) {
        if let url = VoiceInkRefineService.service(for: model).downloadedModelURL {
            NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
        }
    }
}

// MARK: - Building the list

@MainActor
struct ModelCatalogBuilder {
    let localModels: [any TranscriptionModel]
    let providers: [ProviderDescriptor]
    let customTranscriptionModels: [CustomCloudModel]
    let customEnhancementModels: [CustomAIProviderConfig]
    let controller: LocalModelController
    let isProviderConnected: (ProviderDescriptor) -> Bool
    let enhancementModels: (AIProvider) -> [String]

    private var allSections: [ModelCatalogSection] {
        [
            ModelCatalogSection(
                id: ModelCatalogSection.localTranscriptionID, title: "Local Transcription",
                items: localModels.map(ModelCatalogItem.localModel)),
            ModelCatalogSection(
                id: "local-enhancement", title: "Local Enhancement",
                items: VoiceInkRefineModel.allCases.map(ModelCatalogItem.refine) + [.ollama, .localCLI]),
            ModelCatalogSection(id: "cloud", title: "Cloud Providers", items: providers.map(ModelCatalogItem.provider)),
            ModelCatalogSection(
                id: "custom-transcription", title: "Custom Transcription",
                items: customTranscriptionModels.map(ModelCatalogItem.customTranscription),
                addAction: .transcription),
            ModelCatalogSection(
                id: "custom-enhancement", title: "Custom Enhancement",
                items: customEnhancementModels.map(ModelCatalogItem.customEnhancement),
                addAction: .enhancement),
        ]
    }

    func count(for filter: ModelCatalogScope) -> Int {
        allSections.reduce(0) { total, section in
            total + section.items.filter { $0.matches(filter) }.count
        }
    }

    var totalCount: Int {
        allSections.reduce(0) { $0 + $1.items.count }
    }

    func sections(
        scope: ModelCatalogScope?,
        query: String,
        showsAllLocalModels: Bool
    ) -> [ModelCatalogSection] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmedQuery.isEmpty

        return allSections.compactMap { section in
            var items = section.items.filter {
                $0.matches(scope) && matches($0, query: trimmedQuery)
            }

            // Start with the recommended models; searching shows every match.
            var hiddenCount = 0
            let isLocalTranscription = section.id == ModelCatalogSection.localTranscriptionID
            let isExpandable = isLocalTranscription && !isSearching
            if isLocalTranscription {
                items = RecommendedLocalModels.sortedFirst(items)
            }
            if isExpandable && !showsAllLocalModels {
                let visible = items.filter(isShownWhenCollapsed)
                hiddenCount = items.count - visible.count
                items = visible
            }

            // Keep empty custom groups visible so people can still add a model.
            let wantsThisKind: Bool
            switch section.addAction {
            case .transcription?: wantsThisKind = scope == nil || scope == .custom || scope == .transcription
            case .enhancement?: wantsThisKind = scope == nil || scope == .custom || scope == .enhancement
            case nil: wantsThisKind = false
            }
            let keepsEmpty = wantsThisKind && !isSearching
            guard !items.isEmpty || keepsEmpty else { return nil }
            return ModelCatalogSection(
                id: section.id, title: section.title, items: items, addAction: section.addAction,
                hiddenCount: hiddenCount, isExpandable: isExpandable && (hiddenCount > 0 || showsAllLocalModels))
        }
    }

    /// Recommended models, plus anything mid-download so progress never disappears.
    private func isShownWhenCollapsed(_ item: ModelCatalogItem) -> Bool {
        guard case .localModel(let model) = item else { return true }
        if RecommendedLocalModels.names.contains(model.name) { return true }
        if case .downloading = controller.state(for: model) { return true }
        return false
    }

    // MARK: Matching

    private func matches(_ item: ModelCatalogItem, query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.folded(String($0)) }
        guard !words.isEmpty else { return true }
        let haystack = Self.folded(searchText(for: item))
        return words.allSatisfy { haystack.contains($0) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber || $0.isWhitespace }
    }

    private func searchText(for item: ModelCatalogItem) -> String {
        let localTerms = String(localized: "local on-device offline private")
        let enhancementTerms = String(localized: "enhancement cleanup polish")

        switch item {
        case .localModel(let model):
            let family = LocalModelFamily(model: model)
            let specs = controller.specs(for: model)
            var parts = [
                model.displayName, model.name, family.publisher, family.engineName, model.description,
                model.catalogLanguageLabel, localTerms, String(localized: "transcription"),
            ]
            parts.append(model.isMultilingualModel ? String(localized: "multilingual") : String(localized: "English"))
            if model.supportsStreaming { parts.append(String(localized: "real-time streaming live")) }
            if let size = specs.sizeText { parts.append(size) }
            if model is ImportedWhisperModel { parts.append(String(localized: "imported whisper custom")) }
            return parts.joined(separator: " ")
        case .refine(let model):
            return [model.displayName, "VoiceInk", localTerms, enhancementTerms].joined(separator: " ")
        case .ollama:
            return (["Ollama", String(localized: "local server"), enhancementTerms] + enhancementModels(.ollama))
                .joined(separator: " ")
        case .localCLI:
            return ["CLI", String(localized: "command terminal script"), "Claude Codex Copilot Pi", enhancementTerms]
                .joined(separator: " ")
        case .provider(let descriptor):
            var parts = [descriptor.displayName, String(localized: "cloud API")]
            if descriptor.hasTranscription {
                parts.append(String(localized: "transcription"))
                parts += descriptor.transcriptionModels.map(\.displayName)
            }
            if let provider = descriptor.aiProvider {
                parts.append(enhancementTerms)
                parts += enhancementModels(provider)
            }
            if descriptor.supportsRealtime { parts.append(String(localized: "real-time streaming live")) }
            return parts.joined(separator: " ")
        case .customTranscription(let model):
            return [model.displayName, model.modelName, model.apiEndpoint, String(localized: "custom transcription")]
                .joined(separator: " ")
        case .customEnhancement(let provider):
            return [provider.name, provider.modelName, provider.baseURL, String(localized: "custom"), enhancementTerms]
                .joined(separator: " ")
        }
    }
}

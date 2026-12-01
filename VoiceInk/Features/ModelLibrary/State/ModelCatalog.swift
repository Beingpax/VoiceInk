import AppKit
import SwiftUI

// MARK: - Filters

/// Filter pills; several can be on at once. None selected means All.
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

    /// Local, Cloud and Custom are places; Transcription and Enhancement are purposes.
    var isPlace: Bool {
        switch self {
        case .local, .cloud, .custom: return true
        case .transcription, .enhancement: return false
        }
    }
}

// MARK: - Items

enum ModelCatalogItem: Identifiable {
    case localModel(any TranscriptionModel)
    case refine
    case ollama
    case localCLI
    case provider(ProviderDescriptor)
    case customTranscription(CustomCloudModel)
    case customEnhancement(CustomAIProviderConfig)

    var id: String {
        switch self {
        case .localModel(let model): return "local:\(model.name)"
        case .refine: return "refine"
        case .ollama: return "ollama"
        case .localCLI: return "local-cli"
        case .provider(let descriptor): return "provider:\(descriptor.id)"
        case .customTranscription(let model): return "custom-transcription:\(model.id.uuidString)"
        case .customEnhancement(let provider): return "custom-enhancement:\(provider.id.uuidString)"
        }
    }
}

extension ModelCatalogItem {
    /// Where the item runs.
    var place: ModelCatalogScope {
        switch self {
        case .localModel, .refine, .ollama, .localCLI: return .local
        case .provider: return .cloud
        case .customTranscription, .customEnhancement: return .custom
        }
    }

    /// What the item does.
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

    func matches(_ filters: Set<ModelCatalogScope>) -> Bool {
        let places = filters.filter(\.isPlace)
        let purposes = filters.subtracting(places)
        if !places.isEmpty && !places.contains(place) { return false }
        if !purposes.isEmpty && self.purposes.isDisjoint(with: purposes) { return false }
        return true
    }
}

struct ModelCatalogSection: Identifiable {
    enum AddAction {
        case transcription
        case enhancement
    }

    let id: String
    let title: LocalizedStringKey
    let items: [ModelCatalogItem]
    var addAction: AddAction?
    /// Local models left out while only the recommended ones are shown.
    var hiddenCount = 0
    var isExpandable = false
}

// MARK: - Local model metadata

enum RecommendedLocalModels {
    /// Shown first in the local list, in this order; the rest sit behind "Show All".
    static let orderedNames = [
        "parakeet-ultra",
        "cohere-transcribe",
        "sensevoice-small",
        "ggml-large-v3-turbo",
    ]

    static let names = Set(orderedNames)

    /// Recommended models first, then the rest in order.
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

/// The small square icon shown for a catalog row or panel header.
enum CatalogIcon {
    /// A brand logo from the asset catalog.
    case asset(String)
    case symbol(String)
    /// VoiceInk's own app icon.
    case appIcon
}

enum LocalModelFamily {
    case parakeet
    case nemotron
    case whisper
    case transcribeCpp(publisher: String)
    case apple
    case imported
    case refine

    init(model: any TranscriptionModel) {
        switch model {
        case let model as FluidAudioModel:
            self = model.name.hasPrefix("nemotron") ? .nemotron : .parakeet
        case let model as TranscribeCppModel:
            self = .transcribeCpp(publisher: model.publisher)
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
            return .asset(publisher.hasPrefix("Cohere") ? "provider-cohere" : "provider-alibaba")
        case .apple: return .symbol("apple.logo")
        case .refine: return .appIcon
        }
    }

    /// The runtime that runs the model on this Mac.
    var engineName: String {
        switch self {
        case .parakeet, .nemotron: return "FluidAudio"
        case .whisper, .imported: return "whisper.cpp"
        case .transcribeCpp: return "transcribe.cpp"
        case .apple: return "Apple Speech"
        case .refine: return "MLX"
        }
    }

    /// Base hue for the model's segment in the storage strip.
    var hue: Double {
        switch self {
        case .parakeet: return 150
        case .nemotron: return 78
        case .whisper: return 204
        case .transcribeCpp(let publisher): return publisher.hasPrefix("Cohere") ? 326 : 26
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

    init(model: any TranscriptionModel, importedFileURL: URL? = nil) {
        switch model {
        case let model as WhisperModel:
            self.init(registrySize: model.size, ram: model.ramUsage)
        case let model as FluidAudioModel:
            self.init(registrySize: model.size, ram: model.ramUsage)
        case let model as TranscribeCppModel:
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

    static var refine: LocalModelSpecs {
        let bytes = VoiceInkRefineModelDownloader.totalBytes
        return LocalModelSpecs(
            sizeText: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file),
            sizeInMB: Double(bytes) / 1_000_000,
            ramInGB: nil
        )
    }

    /// Parses registry sizes such as "474 MB" or "1.56 GB".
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

/// One place to read and change install state for every on-device engine.
@MainActor
struct LocalModelController {
    let whisperModelManager: WhisperModelManager
    let fluidAudioModelManager: FluidAudioModelManager
    let transcribeCppModelManager: TranscribeCppModelManager
    let refineService: VoiceInkRefineService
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
        case let model as WhisperModel:
            if isWhisperDownloading(model.name) {
                return .downloading(progress: whisperProgress(model.name), isIndeterminate: false)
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

    var refineState: LocalModelInstallState {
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
        LocalModelSpecs(model: model, importedFileURL: model is ImportedWhisperModel ? fileURL(for: model) : nil)
    }

    // MARK: Actions

    func download(_ model: any TranscriptionModel) {
        switch model {
        case let model as WhisperModel: whisperModelManager.startDownload(model)
        case let model as FluidAudioModel: fluidAudioModelManager.startDownload(model)
        case let model as TranscribeCppModel: transcribeCppModelManager.startDownload(model)
        default: break
        }
    }

    func cancelDownload(_ model: any TranscriptionModel) {
        switch model {
        case let model as WhisperModel: whisperModelManager.cancelDownload(model)
        case let model as FluidAudioModel: fluidAudioModelManager.cancelDownload(model)
        case let model as TranscribeCppModel: transcribeCppModelManager.cancelDownload(model)
        default: break
        }
    }

    func delete(_ model: any TranscriptionModel) async {
        switch model {
        case let model as FluidAudioModel:
            fluidAudioModelManager.deleteFluidAudioModel(model)
        case let model as TranscribeCppModel:
            transcribeCppModelManager.deleteModel(model)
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
        default:
            if let url = fileURL(for: model) {
                NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
            }
        }
    }

    func showRefineInFinder() {
        if let url = refineService.downloadedModelURL {
            NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
        }
    }

    // MARK: Whisper progress (main file plus optional Core ML encoder)

    private func isWhisperDownloading(_ name: String) -> Bool {
        whisperModelManager.downloadProgress[name + "_main"] != nil
            || whisperModelManager.downloadProgress[name + "_coreml"] != nil
    }

    private func whisperProgress(_ name: String) -> Double {
        let main = whisperModelManager.downloadProgress[name + "_main"] ?? 0
        let supportsCoreML = !name.contains("q5") && !name.contains("q8")
        guard supportsCoreML else { return main }
        let coreML = whisperModelManager.downloadProgress[name + "_coreml"] ?? 0
        return main * 0.5 + coreML * 0.5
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

    /// Every item, in the order the catalog shows its groups.
    private var allSections: [ModelCatalogSection] {
        [
            ModelCatalogSection(
                id: "local", title: "Local Transcription", items: localModels.map(ModelCatalogItem.localModel)),
            ModelCatalogSection(id: "local-enhancement", title: "Local Enhancement", items: [.refine, .ollama, .localCLI]),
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

    /// How many items one filter pill would show on its own.
    func count(for filter: ModelCatalogScope) -> Int {
        allSections.reduce(0) { total, section in
            total + section.items.filter { $0.matches([filter]) }.count
        }
    }

    var totalCount: Int {
        allSections.reduce(0) { $0 + $1.items.count }
    }

    func sections(
        filters: Set<ModelCatalogScope>,
        query: String,
        showsAllLocalModels: Bool
    ) -> [ModelCatalogSection] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmedQuery.isEmpty
        let places = filters.filter(\.isPlace)
        let purposes = filters.subtracting(places)
        let showsCustom = places.isEmpty || places.contains(.custom)

        return allSections.compactMap { section in
            var items = section.items.filter {
                $0.matches(filters) && matches($0, query: trimmedQuery)
            }

            // Start with the recommended models; searching shows every match.
            var hiddenCount = 0
            let isLocalTranscription = section.id == "local"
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
            case .transcription?: wantsThisKind = purposes.isEmpty || purposes.contains(.transcription)
            case .enhancement?: wantsThisKind = purposes.isEmpty || purposes.contains(.enhancement)
            case nil: wantsThisKind = false
            }
            let keepsEmpty = wantsThisKind && showsCustom && !isSearching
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

    /// Every query word must appear in the item's text.
    private func matches(_ item: ModelCatalogItem, query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.folded(String($0)) }
        guard !words.isEmpty else { return true }
        let haystack = Self.folded(searchText(for: item))
        return words.allSatisfy { haystack.contains($0) }
    }

    /// Ignores case, accents and punctuation.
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
        case .refine:
            return [VoiceInkRefineService.modelName, "VoiceInk", localTerms, enhancementTerms].joined(separator: " ")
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

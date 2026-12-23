import Combine
import Foundation

enum ModelUpgrade: Identifiable {
    case cohere(TranscribeCppModel, CohereMetalBundle)
    case refine(VoiceInkRefineService)

    var id: String {
        switch self {
        case .cohere(let model, _): model.name
        case .refine(let service): service.modelName
        }
    }

    /// Identifies this release, so a later one is offered again.
    var offerID: String {
        switch self {
        case .cohere: "\(id)@gpu"
        case .refine(let service): "\(id)@\(service.model.revision)"
        }
    }

    var name: String {
        switch self {
        case .cohere(let model, _): model.displayName
        case .refine(let service): service.model.displayName
        }
    }

    var icon: CatalogIcon {
        switch self {
        case .cohere(let model, _): LocalModelFamily(model: model).icon
        case .refine: LocalModelFamily.refine.icon
        }
    }

    var benefit: String {
        switch self {
        case .cohere: String(localized: "Faster transcription")
        case .refine(let service): service.model.upgradeBenefit
        }
    }

    var bytes: Int64 {
        switch self {
        case .cohere(_, let bundle): bundle.totalSize
        case .refine(let service): service.model.totalBytes
        }
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    @MainActor
    static var available: [ModelUpgrade] {
        let cohere = TranscriptionModelRegistry.models.compactMap { model -> ModelUpgrade? in
            guard let model = model as? TranscribeCppModel,
                let bundle = TranscribeCppModelManager.shared.metalUpgrade(for: model)
            else { return nil }
            return .cohere(model, bundle)
        }
        let refine = VoiceInkRefineService.all
            .filter { $0.canUpgrade && !$0.hasActiveDownload }
            .map(ModelUpgrade.refine)
        return cohere + refine
    }

    @MainActor
    var isInstalled: Bool {
        switch self {
        case .cohere(let model, _): TranscribeCppModelManager.shared.usesMetalEngine(model)
        case .refine(let service): service.isDownloaded && !service.needsUpgrade
        }
    }

    @MainActor
    var isActive: Bool {
        switch self {
        case .cohere(let model, _): TranscribeCppModelManager.shared.hasActiveTask(model)
        case .refine(let service): service.hasActiveDownload
        }
    }

    @MainActor
    var progress: Double {
        if isInstalled { return 1 }
        switch self {
        case .cohere(let model, _):
            // Verifying keeps the last fraction, so the bar doesn't jump to 100% between files.
            return TranscribeCppModelManager.shared.downloadStatus(for: model)?.fractionCompleted ?? 0
        case .refine(let service):
            return service.hasActiveDownload ? service.downloadProgress : 0
        }
    }

    @MainActor
    func start() {
        switch self {
        case .cohere(let model, _): TranscribeCppModelManager.shared.startMetalUpgrade(model)
        case .refine(let service): service.startDownload()
        }
    }
}

@MainActor
final class ModelUpgradePromptCoordinator: ObservableObject, Identifiable {
    static let shared = ModelUpgradePromptCoordinator()

    enum Phase: Equatable {
        case offer
        case upgrading
        case finished
        case failed
    }

    @Published private(set) var isVisible = false
    @Published private(set) var phase: Phase = .offer
    @Published private(set) var items: [ModelUpgrade] = []

    private static let offeredKey = "OfferedModelUpgrades"
    private static let showDelay: Duration = .seconds(4)

    private var hasScheduled = false
    private var observation: AnyCancellable?

    private init() {}

    func scheduleIfNeeded() {
        guard !hasScheduled else { return }
        hasScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.showDelay)
            self?.presentIfEligible()
        }
    }

    private func presentIfEligible() {
        let available = ModelUpgrade.available
        let offered = Set(UserDefaults.standard.stringArray(forKey: Self.offeredKey) ?? [])
        // Not over the GitHub star card; the next launch tries again.
        guard available.contains(where: { !offered.contains($0.offerID) }),
            !GitHubStarPromptCoordinator.shared.isVisible
        else { return }
        UserDefaults.standard.set(offered.union(available.map(\.offerID)).sorted(), forKey: Self.offeredKey)
        items = available
        phase = .offer
        isVisible = true
    }

    private var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.bytes }
    }

    var downloadSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var downloadedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(progress * Double(totalBytes)), countStyle: .file)
    }

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        let done = items.reduce(0.0) { $0 + $1.progress * Double($1.bytes) }
        return min(max(done / Double(totalBytes), 0), 1)
    }

    func upgrade() {
        guard phase == .offer || phase == .failed else { return }
        phase = .upgrading
        for item in items where !item.isInstalled {
            item.start()
        }
        // Delivered after each change lands, so the models' state is current when read.
        let changes = [TranscribeCppModelManager.shared.objectWillChange]
            + VoiceInkRefineService.all.map(\.objectWillChange)
        observation = Publishers.MergeMany(changes)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPhase() }
        refreshPhase()
    }

    func dismiss() {
        isVisible = false
        if phase != .upgrading { observation = nil }
    }

    private func refreshPhase() {
        // Waits for every download to end, so one failure doesn't hide the others' progress.
        guard phase == .upgrading, !items.contains(where: { $0.isActive }) else { return }
        if items.allSatisfy({ $0.isInstalled }) {
            finish()
        } else {
            phase = .failed
            observation = nil
        }
    }

    private func finish() {
        phase = .finished
        observation = nil
        guard !isVisible else { return }
        NotificationManager.shared.showNotification(
            title: String(localized: "Your models are up to date"),
            type: .success
        )
    }
}

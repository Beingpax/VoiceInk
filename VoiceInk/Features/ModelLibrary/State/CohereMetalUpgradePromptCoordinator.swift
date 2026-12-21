import Combine
import Foundation

// Offers the GPU engine once to people who already use Cohere Transcribe 2 or Nano on a Mac that runs it.
@MainActor
final class CohereMetalUpgradePromptCoordinator: ObservableObject {
    static let shared = CohereMetalUpgradePromptCoordinator()

    enum Phase: Equatable {
        case offer
        case upgrading
        case finished
        case failed
    }

    struct Item: Identifiable {
        let model: TranscribeCppModel
        let bytes: Int64
        var id: String { model.name }
    }

    @Published private(set) var isVisible = false
    @Published private(set) var phase: Phase = .offer
    @Published private(set) var items: [Item] = []

    private static let shownKey = "CohereMetalUpgradePromptShown"
    private static let showDelay: Duration = .seconds(4)

    private let manager = TranscribeCppModelManager.shared
    private var hasScheduled = false
    private var observation: AnyCancellable?

    private init() {}

    // Call when the main window appears; it checks once per launch and shows at most once ever.
    func scheduleIfNeeded() {
        guard !hasScheduled, !UserDefaults.standard.bool(forKey: Self.shownKey) else { return }
        hasScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.showDelay)
            self?.presentIfEligible()
        }
    }

    private func presentIfEligible() {
        let eligible = TranscriptionModelRegistry.models.compactMap { model -> Item? in
            guard let model = model as? TranscribeCppModel, let bundle = manager.metalUpgrade(for: model) else { return nil }
            return Item(model: model, bytes: bundle.totalSize)
        }
        // Not over the GitHub star card; the next launch tries again.
        guard !eligible.isEmpty, !GitHubStarPromptCoordinator.shared.isVisible else { return }
        UserDefaults.standard.set(true, forKey: Self.shownKey)
        items = eligible
        phase = .offer
        isVisible = true
    }

    var modelNames: String {
        ListFormatter.localizedString(byJoining: items.map(\.model.displayName))
    }

    var downloadSize: String {
        ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.bytes }, countStyle: .file)
    }

    // Overall download progress, weighted by each model's size.
    var progress: Double {
        let total = items.reduce(0) { $0 + $1.bytes }
        guard total > 0 else { return 0 }
        let done = items.reduce(0.0) { sum, item in
            let fraction: Double
            if manager.usesMetalEngine(item.model) {
                fraction = 1
            } else if let status = manager.downloadStatus(for: item.model) {
                // Verifying keeps the last fraction, so the bar doesn't jump to 100% between files.
                fraction = status.fractionCompleted
            } else {
                fraction = 0
            }
            return sum + fraction * Double(item.bytes)
        }
        return min(max(done / Double(total), 0), 1)
    }

    func upgrade() {
        guard phase == .offer || phase == .failed else { return }
        phase = .upgrading
        for item in items where !manager.usesMetalEngine(item.model) {
            manager.startMetalUpgrade(item.model)
        }
        // Delivered after each change lands, so the manager's state is current when read.
        observation = manager.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPhase() }
        refreshPhase()
    }

    /// Hides the sheet; an upgrade in progress keeps going and reports when it's done.
    func dismiss() {
        isVisible = false
        if phase != .upgrading { observation = nil }
    }

    private func refreshPhase() {
        guard phase == .upgrading else { return }
        if items.allSatisfy({ manager.usesMetalEngine($0.model) }) {
            finish()
        } else if !items.contains(where: { manager.hasActiveTask($0.model) }) {
            phase = .failed
            observation = nil
        }
    }

    private func finish() {
        phase = .finished
        observation = nil
        // The open sheet shows the result itself; a hidden one reports through a notification.
        guard !isVisible else { return }
        NotificationManager.shared.showNotification(
            title: String(localized: "Cohere Transcribe is now faster"),
            type: .success
        )
    }
}

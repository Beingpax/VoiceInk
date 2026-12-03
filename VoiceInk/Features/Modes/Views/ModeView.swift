import SwiftData
import SwiftUI

enum ConfigurationMode: Hashable {
    case add
    case edit(ModeConfig)

    var editingID: UUID? {
        if case .edit(let config) = self { return config.id }
        return nil
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .add:
            hasher.combine(0)
        case .edit(let config):
            hasher.combine(1)
            hasher.combine(config.id)
        }
    }

    static func == (lhs: ConfigurationMode, rhs: ConfigurationMode) -> Bool {
        switch (lhs, rhs) {
        case (.add, .add):
            return true
        case (.edit(let lhsConfig), .edit(let rhsConfig)):
            return lhsConfig.id == rhsConfig.id
        default:
            return false
        }
    }
}

struct ModeView: View {
    @StateObject private var modeManager = ModeManager.shared
    @StateObject private var modeWarmupStore = ModeFormWarmupStore.shared
    @EnvironmentObject private var enhancementService: AIEnhancementService
    @EnvironmentObject private var aiService: AIService
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject private var navigation: MainWindowNavigation
    @State private var activePanel: ConfigurationMode?
    @State private var panelID = UUID()
    @State private var pendingDeletion: ModeConfig?
    @StateObject private var promptEditor = PromptEditorPresenter()

    var body: some View {
        VStack(spacing: 0) {
            AppScreenHeader(
                title: "Modes",
                infoMessage: "Modes help you set up VoiceInk for different writing tasks, workflows, and scenarios.",
                infoURL: "https://tryvoiceink.com/docs/modes"
            ) {}

            ScrollView {
                Group {
                    if modeManager.configurations.isEmpty {
                        emptyState
                    } else {
                        ModeCatalogList(
                            modeManager: modeManager,
                            onAdd: { openPanel(mode: .add) },
                            onEdit: { openPanel(mode: .edit($0)) },
                            onDelete: { pendingDeletion = $0 }
                        )
                    }
                }
                .padding(.horizontal, ModelCatalogLayout.horizontalInset)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sidePanel(
            isPresented: .init(
                get: { activePanel != nil },
                set: { if !$0 { closePanel() } }
            ), dismissOnExitCommand: false
        ) {
            if let activePanel {
                ModeConfigEditorView(
                    mode: activePanel,
                    modeManager: modeManager,
                    promptEditor: promptEditor,
                    onDismiss: closePanel
                )
                .environmentObject(modeWarmupStore)
                .id(panelID)
            }
        }
        // After the side panel, so the panel blurs behind the editor too.
        .centeredSheet(
            item: promptEditor.request,
            dismissesOnBackgroundClick: false,
            onDismiss: promptEditor.dismiss
        ) { request in
            PromptEditorView(
                mode: request.mode,
                onDismiss: promptEditor.dismiss,
                onSave: request.onSave,
                onDelete: request.onDelete
            )
            .environmentObject(enhancementService)
            .id(request.id)
        }
        .confirmationDialog(
            "Delete Mode?",
            isPresented: .init(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { config in
            Button("Delete", role: .destructive) {
                if activePanel?.editingID == config.id {
                    closePanel()
                }
                _ = modeManager.removeConfiguration(with: config.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { config in
            Text(
                String(
                    format: String(localized: "Are you sure you want to delete '%@'? This action cannot be undone."),
                    config.name
                )
            )
        }
        .onChange(of: navigation.modeEditRequest, initial: true) { _, id in
            guard let id else { return }
            navigation.modeEditRequest = nil
            if let config = modeManager.configurations.first(where: { $0.id == id }) {
                openPanel(mode: .edit(config))
            }
        }
        .onAppear {
            modeWarmupStore.configure(
                aiService: aiService,
                enhancementService: enhancementService,
                transcriptionModelManager: transcriptionModelManager
            )
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 26))
                .foregroundStyle(AppTheme.Text.muted)
            Text("Create your first mode")
                .font(.system(size: 14, weight: .medium))
            Text("Set how VoiceInk transcribes and formats your speech, then start dictating in any app.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
                .multilineTextAlignment(.center)
            CatalogAddButton(title: "New Mode") {
                openPanel(mode: .add)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
    }

    private func openPanel(mode: ConfigurationMode) {
        panelID = UUID()
        activePanel = mode
    }

    private func closePanel() {
        promptEditor.dismiss()
        activePanel = nil
    }
}

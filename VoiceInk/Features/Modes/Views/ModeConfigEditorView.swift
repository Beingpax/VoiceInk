import SwiftUI

struct ModeConfigEditorView: View {
    let mode: ConfigurationMode
    let modeManager: ModeManager
    let onDismiss: () -> Void
    // Not observed, so presenting the prompt editor doesn't rebuild the whole form mid-animation.
    let promptEditor: PromptEditorPresenter

    @EnvironmentObject private var enhancementService: AIEnhancementService
    @EnvironmentObject private var aiService: AIService
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject private var modeWarmupStore: ModeFormWarmupStore

    @State private var draft: ModeConfigDraft
    @State private var validationErrors: [ModeValidationError] = []
    @State private var showValidationAlert = false
    @State private var didSaveConfiguration = false

    init(
        mode: ConfigurationMode,
        modeManager: ModeManager,
        promptEditor: PromptEditorPresenter,
        onDismiss: @escaping () -> Void
    ) {
        self.mode = mode
        self.modeManager = modeManager
        self.promptEditor = promptEditor
        self.onDismiss = onDismiss
        _draft = State(initialValue: ModeConfigDraft(mode: mode, modeManager: modeManager))
    }

    var body: some View {
        ModeConfigFormView(
            mode: mode,
            modeManager: modeManager,
            draft: $draft,
            validationErrors: $validationErrors,
            showValidationAlert: $showValidationAlert,
            onDismiss: onDismiss,
            onSave: saveConfiguration,
            onDelete: deleteConfiguration,
            openPromptEditor: openPromptEditor
        )
        .onAppear(perform: prepareView)
        .onDisappear(perform: cleanupUnsavedShortcutIfNeeded)
        .onExitCommand(perform: handleExitCommand)
    }

    // The Modes page shows the editor over the whole window, like History's full view.
    private func openPromptEditor(mode: PromptEditorView.Mode) {
        promptEditor.present(mode, onSave: handlePromptSaved, onDelete: handlePromptDeleted)
    }

    private func handlePromptSaved(_ prompt: CustomPrompt) {
        draft.selectedPromptId = prompt.id
    }

    private func handlePromptDeleted(_ prompt: CustomPrompt) {
        enhancementService.deletePrompt(prompt)
        if draft.selectedPromptId == prompt.id {
            draft.selectedPromptId = enhancementService.allPrompts.first?.id
        }
    }

    private func handleExitCommand() {
        if promptEditor.request != nil {
            promptEditor.dismiss()
        } else {
            onDismiss()
        }
    }

    private func prepareView() {
        modeWarmupStore.configure(
            aiService: aiService,
            enhancementService: enhancementService,
            transcriptionModelManager: transcriptionModelManager
        )

        let snapshot = modeWarmupStore.snapshot

        if case .add = mode {
            draft.applyAddModeDefaults(snapshot: snapshot)
            draft.inheritUsableTranscriptionModelSelection(from: snapshot)
        } else if let selectedModelName = draft.selectedTranscriptionModelName,
            !snapshot.hasUsableTranscriptionModel(named: selectedModelName)
        {
            draft.selectedTranscriptionModelName = nil
        }

        draft.ensurePromptSelection(firstPromptId: snapshot.firstPromptId)

        if let selectedModelName = draft.selectedTranscriptionModelName,
            let model = snapshot.transcriptionModel(named: selectedModelName)
        {
            draft.useCompatibleLanguage(for: model)
        }
    }

    private func saveConfiguration() {
        let config = draft.makeConfig(mode: mode)
        let validator = ModeValidator(modeManager: modeManager)
        validationErrors = validator.validateForSave(config: config, mode: mode)

        if !validationErrors.isEmpty {
            showValidationAlert = true
            return
        }

        switch mode {
        case .add:
            modeManager.addConfiguration(config)
        case .edit:
            modeManager.updateConfiguration(config)
        }

        didSaveConfiguration = true
        onDismiss()
    }

    private func deleteConfiguration() -> ModeRemovalResult {
        let result = modeManager.removeConfiguration(with: draft.id)
        switch result {
        case .removed, .notFound:
            onDismiss()
        case .blockedDefault:
            break
        }
        return result
    }

    private func cleanupUnsavedShortcutIfNeeded() {
        guard case .add = mode, !didSaveConfiguration else {
            return
        }

        ShortcutStore.removeShortcutStorage(for: .mode(draft.id))
    }
}

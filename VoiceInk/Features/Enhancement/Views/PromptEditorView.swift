import SwiftUI

/// Asks the Modes page to show the prompt editor over the whole window.
@MainActor
final class PromptEditorPresenter: ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let mode: PromptEditorView.Mode
        let onSave: (CustomPrompt) -> Void
        let onDelete: ((CustomPrompt) -> Void)?
    }

    @Published private(set) var request: Request?

    func present(
        _ mode: PromptEditorView.Mode,
        onSave: @escaping (CustomPrompt) -> Void,
        onDelete: ((CustomPrompt) -> Void)?
    ) {
        request = Request(mode: mode, onSave: onSave, onDelete: onDelete)
    }

    func dismiss() {
        request = nil
    }
}

struct PromptEditorView: View {
    enum Mode {
        case add
        case edit(CustomPrompt)
    }

    let mode: Mode
    let onDismiss: () -> Void
    let onSave: (CustomPrompt) -> Void
    let onDelete: ((CustomPrompt) -> Void)?

    @EnvironmentObject private var enhancementService: AIEnhancementService
    @State private var title: String
    @State private var promptText: String
    @State private var showDeleteConfirmation = false
    @StateObject private var editorController = PromptTextEditorController()
    @FocusState private var isTitleFocused: Bool

    private var editingPrompt: CustomPrompt? {
        if case .edit(let prompt) = mode { return prompt }
        return nil
    }

    private var isAdding: Bool { editingPrompt == nil }

    private var canDeletePrompt: Bool {
        editingPrompt != nil && onDelete != nil
    }

    /// Empty, or still only the starter text a new prompt opens with.
    private var hasNoInstructions: Bool {
        let text = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text == PromptTemplates.newPromptText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSaveDisabled: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasNoInstructions
    }

    private var usedVariables: Set<PromptVariable> {
        PromptVariable.variables(in: promptText)
    }

    private var showsTemplates: Bool {
        isAdding && hasNoInstructions
    }

    init(
        mode: Mode,
        onDismiss: @escaping () -> Void,
        onSave: @escaping (CustomPrompt) -> Void,
        onDelete: ((CustomPrompt) -> Void)? = nil
    ) {
        self.mode = mode
        self.onDismiss = onDismiss
        self.onSave = onSave
        self.onDelete = onDelete
        switch mode {
        case .add:
            _title = State(initialValue: "")
            _promptText = State(initialValue: PromptTemplates.newPromptText)
        case .edit(let prompt):
            _title = State(initialValue: prompt.title)
            _promptText = State(initialValue: prompt.promptText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            hairline

            if showsTemplates {
                templateRow
                hairline
            }

            PromptTextEditor(
                text: $promptText,
                controller: editorController,
                placeholder: String(localized: "Describe what the AI should do with {{transcript}}…"),
                blankText: isAdding ? PromptTemplates.newPromptText : ""
            )
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            hairline
            addBar
            hairline
            footer
        }
        // Focus once the sheet has settled; AppKit's field editor doesn't follow the scale-in.
        .task {
            try? await Task.sleep(for: .seconds(CenteredSheetMotion.duration))
            guard !Task.isCancelled else { return }
            if isAdding {
                isTitleFocused = true
            } else {
                // Start in the instructions, not with the name selected.
                editorController.focus()
            }
        }
        .confirmationDialog(
            "Delete Prompt?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: deletePrompt)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                String(
                    format: String(localized: "Are you sure you want to delete '%@'? This action cannot be undone."),
                    title))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            TextField("Prompt name", text: $title)
                .textFieldStyle(.plain)
                .font(.title3.weight(.semibold))
                .focused($isTitleFocused)

            Spacer(minLength: 8)

            GlassCloseButton(action: onDismiss)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }

    private var templateRow: some View {
        HStack(spacing: 6) {
            Text("Start from")
                .font(.callout)
                .foregroundStyle(AppTheme.Text.secondary)

            ForEach(PromptTemplates.all) { template in
                Button(template.title) {
                    if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        title = template.title
                    }
                    promptText = template.promptText
                }
                .glassSecondaryButton(.small)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    // MARK: Add

    private var addBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text("Add")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(AppTheme.Text.secondary)
                InfoTip(
                    "Adds it to the prompt at the cursor, like {{screen_context}}; click again to remove it. VoiceInk sends your words and any added context along with the prompt.",
                    learnMoreURL: DocsLink.promptVariables
                )
            }

            // Scrolls instead of truncating when the sheet is narrow or titles are long.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PromptVariable.allCases) { variable in
                        PromptAddButton(
                            variable: variable,
                            isAdded: usedVariables.contains(variable)
                        ) {
                            editorController.toggle(variable)
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .padding(.horizontal, 18)
        .frame(height: 48)
    }

    // MARK: Footer

    // Same buttons as the mode panel's footer.
    private var footer: some View {
        HStack(spacing: 10) {
            if canDeletePrompt {
                Button {
                    showDeleteConfirmation = true
                } label: {
                    Text("Delete")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 4)
                }
                .glassPrimaryButton(.large)
            }

            Spacer(minLength: 8)

            Button(action: save) {
                Text("Save")
                    .fontWeight(.semibold)
                    .padding(.horizontal, 4)
            }
            .glassPrimaryButton(.large)
            .disabled(isSaveDisabled)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Save this prompt (⌘↵)")
        }
        .padding(.horizontal, 18)
        .frame(height: 54)
    }

    private var hairline: some View {
        Rectangle()
            .fill(AppTheme.Border.subtle)
            .frame(height: 1)
    }

    // MARK: Actions

    private func save() {
        let prompt: CustomPrompt
        switch mode {
        case .add:
            prompt = enhancementService.addPrompt(title: title, promptText: promptText)
        case .edit(let existing):
            prompt = CustomPrompt(id: existing.id, title: title, promptText: promptText)
            enhancementService.updatePrompt(prompt)
        }
        onSave(prompt)
        onDismiss()
    }

    private func deletePrompt() {
        guard let prompt = editingPrompt, canDeletePrompt else { return }
        onDelete?(prompt)
        onDismiss()
    }
}

/// Adds a variable to the prompt, or removes it once added.
private struct PromptAddButton: View {
    let variable: PromptVariable
    let isAdded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(variable.title, systemImage: isAdded ? "checkmark" : "plus")
                .fontWeight(.medium)
        }
        .glassSecondaryButton(.small)
        .help(isAdded ? String(localized: "Remove from prompt") : variable.helpText)
        .accessibilityLabel(
            Text(
                String(
                    format: isAdded ? String(localized: "Remove %@") : String(localized: "Add %@"),
                    variable.title)))
    }
}

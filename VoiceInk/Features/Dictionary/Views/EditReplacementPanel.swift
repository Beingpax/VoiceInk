import SwiftData
import SwiftUI

struct EditReplacementPanel: View {
    let replacement: WordReplacement
    let onDismiss: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var originalWord: String
    @State private var replacementWord: String
    @State private var alertMessage: String?
    @FocusState private var isOriginalFocused: Bool

    init(replacement: WordReplacement, onDismiss: @escaping () -> Void) {
        self.replacement = replacement
        self.onDismiss = onDismiss
        _originalWord = State(initialValue: replacement.originalText)
        _replacementWord = State(initialValue: replacement.replacementText)
    }

    private var canSave: Bool {
        !WordReplacementVariants.parse(originalWord).isEmpty
            && !replacementWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        QuickPanelScaffold {
            SettingsPanelContent(topInset: 76, bottomInset: 66) {
                SettingsSection {
                    TextField("Original Text", text: $originalWord, prompt: Text("Original text (use commas for multiple)"))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .focused($isOriginalFocused)
                        .onSubmit(save)
                } header: {
                    Text("Original Text")
                }

                SettingsSection {
                    TextField(
                        "Replacement Text", text: $replacementWord, prompt: Text("Replacement text"), axis: .vertical
                    )
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .lineLimit(3...12)
                } header: {
                    Text("Replacement Text")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } header: {
            header
        } footer: {
            footer
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isOriginalFocused = true
            }
        }
        .alert("Word Replacement", isPresented: isShowingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Edit Word Replacement")
                .font(.headline)
                .fontWeight(.semibold)

            Spacer()

            CatalogCloseButton(action: onDismiss)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button(action: delete) {
                Text("Delete")
                    .fontWeight(.semibold)
                    .padding(.horizontal, 4)
            }
            .catalogPrimaryButton(.large)

            Spacer()

            Button(action: save) {
                Text("Save")
                    .fontWeight(.semibold)
                    .padding(.horizontal, 4)
            }
            .catalogPrimaryButton(.large)
            .disabled(!canSave)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.footerHeight)
    }

    private var isShowingAlert: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )
    }

    private func save() {
        guard canSave else { return }
        if let error = DictionaryService.updateWordReplacement(
            replacement,
            original: originalWord,
            replacementText: replacementWord,
            context: modelContext
        ) {
            alertMessage = error
            return
        }
        onDismiss()
    }

    private func delete() {
        if let error = DictionaryService.removeWordReplacement(replacement, context: modelContext) {
            alertMessage = error
            return
        }
        onDismiss()
    }
}

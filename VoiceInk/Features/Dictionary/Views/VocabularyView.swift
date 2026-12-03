import SwiftData
import SwiftUI

struct VocabularyView: View {
    @Query private var vocabularyWords: [VocabularyWord]
    @Environment(\.modelContext) private var modelContext
    @State private var newWord = ""
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var sortMode: VocabularySortMode = .wordAsc
    @State private var showInfoPopover = false

    init() {
        _sortMode = State(initialValue: DictionarySortService.shared.savedVocabularyMode())
    }

    private var sortedItems: [VocabularyWord] {
        DictionarySortService.shared.sortVocabulary(vocabularyWords, by: sortMode)
    }

    private var canAdd: Bool {
        !newWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            listHeader

            VStack(spacing: 0) {
                DictionaryComposerRow(canAdd: canAdd, addHelp: "Add word", onAdd: addWords) {
                    TextField("", text: $newWord, prompt: Text("Add word to vocabulary"))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onSubmit { addWords() }
                        .labelsHidden()
                }

                Divider()
                    .opacity(0.6)

                if vocabularyWords.isEmpty {
                    DictionaryEmptyState(kind: .vocabulary)
                } else {
                    wordFlow
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .appGroupedCard()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert("Vocabulary", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    private var wordFlow: some View {
        FlowLayout(spacing: 8) {
            ForEach(sortedItems) { item in
                VocabularyWordView(item: item) {
                    removeWord(item)
                }
            }
        }
    }

    private var listHeader: some View {
        DictionaryListHeader(title: "Vocabulary", count: vocabularyWords.count) {
            DictionaryInfoButton(isPresented: $showInfoPopover, help: "Vocabulary examples") {
                VocabularyInfoPopover()
            }
        } accessory: {
            if !vocabularyWords.isEmpty {
                DictionarySortMenu<VocabularySortMode>(
                    selection: sortBinding,
                    options: [
                        (.wordAsc, "A–Z"),
                        (.wordDesc, "Z–A"),
                        (.newest, "Newest First"),
                        (.oldest, "Oldest First"),
                    ]
                )
            }
        }
    }

    private var sortBinding: Binding<VocabularySortMode> {
        Binding(
            get: { sortMode },
            set: { mode in
                sortMode = mode
                DictionarySortService.shared.saveVocabularyMode(mode)
            }
        )
    }

    private func addWords() {
        let input = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        if let error = DictionaryService.addVocabularyWords(
            input, existing: Array(vocabularyWords), context: modelContext)
        {
            alertMessage = error
            showAlert = true
            return
        }
        newWord = ""
    }

    private func removeWord(_ word: VocabularyWord) {
        if let error = DictionaryService.removeVocabularyWord(word, context: modelContext) {
            alertMessage = error
            showAlert = true
        }
    }
}

struct VocabularyInfoPopover: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How to use Vocabulary")
                .font(.headline)

            Text(
                "Vocabulary helps supported transcription models and AI enhancement preserve important names, technical terms, and unique spellings."
            )
            .font(.subheadline)
            .foregroundColor(AppTheme.Text.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text("Add one entry at a time, or paste multiple entries separated by commas.")
                .font(.subheadline)
                .foregroundColor(AppTheme.Text.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("Examples")
                .font(.subheadline)
                .foregroundColor(AppTheme.Text.secondary)

            Text(verbatim: "Prakash, VoiceInk, SwiftData, WebSocket")
                .font(.callout)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.Surface.textBackground)
                .cornerRadius(AppTheme.Radius.small)
        }
        .padding()
        .frame(width: 320)
    }
}

struct VocabularyWordView: View {
    let item: VocabularyWord
    let onDelete: () -> Void

    var body: some View {
        DictionaryPill(onRemove: onDelete, removeHelp: "Remove word") {
            Text(item.word)
                .lineLimit(1)
        }
    }
}

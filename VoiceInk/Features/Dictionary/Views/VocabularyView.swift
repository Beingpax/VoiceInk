import SwiftData
import SwiftUI

struct VocabularyView: View {
    @Query(sort: \VocabularyWord.word) private var vocabularyWords: [VocabularyWord]
    @Environment(\.modelContext) private var modelContext
    #if OKLABS
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @ObservedObject private var modeManager = ModeManager.shared
    #endif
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
                        .font(.body)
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

            #if OKLABS
            if let limits = elevenLabsKeytermLimits {
                keytermUsage(limits: limits)
                    .padding(.top, 8)
            }
            #endif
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
        #if OKLABS
        if let limits = elevenLabsKeytermLimits {
            let words = vocabularyWords.map(\.word)
            let saved = CustomVocabularyService.snapshot(terms: words).savedTerms
            let proposed = CustomVocabularyService.snapshot(
                terms: words + DictionaryService.vocabularyWords(in: input)).savedTerms
            let additions = Set(proposed).subtracting(saved)
            let current = Keyterms.limit(saved, limits: limits)
            let after = Keyterms.limit(proposed, limits: limits)
            if !Set(after.terms).isSuperset(of: additions.union(current.terms)) {
                alertMessage = String(localized: "These entries exceed the active ElevenLabs keyterm limits or contain unsupported characters.")
                showAlert = true
                return
            }
        }
        #endif
        if let error = DictionaryService.addVocabularyWords(
            input, existing: Array(vocabularyWords), context: modelContext)
        {
            alertMessage = error
            showAlert = true
            return
        }
        newWord = ""
    }

    #if OKLABS
    private var elevenLabsKeytermLimits: ScribeKeytermLimits? {
        guard let mode = modeManager.currentEffectiveConfiguration,
            let selection = mode.selectedTranscriptionModelName,
            let model = TranscriptionModelRegistry.model(
                forSelectionKey: selection, in: transcriptionModelManager.allAvailableModels),
            model.provider == .elevenLabs
        else { return nil }

        if TranscriptionRealtimeSupport.isEnabled(for: model, modeValue: mode.isRealtimeTranscriptionEnabled) {
            return OKLabsSettings.usesForkScribeEngine ? .realtime : .upstreamRealtime
        }
        return .batch
    }

    private func savedKeyterms() -> [String] {
        CustomVocabularyService.snapshot(terms: vocabularyWords.map(\.word)).savedTerms
    }

    private func keytermUsage(limits: ScribeKeytermLimits) -> some View {
        let selection = Keyterms.limit(savedKeyterms(), limits: limits)
        return VStack(alignment: .leading, spacing: 3) {
            if let total = limits.maxTotalCharacters {
                Text("ElevenLabs keyterms: \(selection.terms.count)/\(limits.maxTerms) terms, \(selection.characterCount)/\(total) characters")
            } else if let perTerm = limits.maxTermCharacters, let words = limits.maxWordsPerTerm {
                Text("ElevenLabs keyterms: \(selection.terms.count)/\(limits.maxTerms) terms, up to \(perTerm) characters and \(words) words per term")
            } else if let perTerm = limits.maxTermCharacters {
                Text("ElevenLabs keyterms: \(selection.terms.count)/\(limits.maxTerms) terms, up to \(perTerm) characters per term")
            }
            if selection.droppedCount > 0 {
                Text("Entries outside the current limits: \(selection.droppedCount)")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    #endif

    private func removeWord(_ word: VocabularyWord) {
        if let error = DictionaryService.removeVocabularyWord(word, context: modelContext) {
            alertMessage = error
            showAlert = true
        }
    }
}

struct VocabularyInfoPopover: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How to use Vocabulary")
                .font(.body.weight(.semibold))

            Text(
                "Vocabulary helps supported transcription models and AI enhancement preserve important names, technical terms, and unique spellings."
            )
            .dictionaryInfoText()

            Text("Add one entry at a time, or paste multiple entries separated by commas.")
                .dictionaryInfoText()

            Divider()

            Text("Examples")
                .dictionaryInfoLabel()

            Text(verbatim: "Prakash, VoiceInk, SwiftData, WebSocket")
                .dictionaryExampleBox()

            DictionaryLearnMoreLink()
        }
        .padding(16)
        .frame(width: 320)
    }
}

struct VocabularyWordView: View {
    let item: VocabularyWord
    let onDelete: () -> Void

    var body: some View {
        AppPill(onRemove: onDelete, removeHelp: "Remove word") {
            Text(item.word)
                .lineLimit(1)
        }
    }
}

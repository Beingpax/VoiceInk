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

    private func toggleSort() {
        let service = DictionarySortService.shared
        sortMode = service.nextVocabularyMode(after: sortMode)
        service.saveVocabularyMode(sortMode)
    }

    private var sortIconName: String {
        switch sortMode {
        case .wordAsc: "chevron.up"
        case .wordDesc: "chevron.down"
        case .newest: "clock.arrow.circlepath"
        case .oldest: "clock"
        }
    }

    private var shouldShowAddButton: Bool {
        !newWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("", text: $newWord, prompt: Text("Add word to vocabulary"))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
                    .onSubmit { addWords() }
                    .labelsHidden()

                if shouldShowAddButton {
                    AddIconButton(
                        helpText: "Add word",
                        isDisabled: !shouldShowAddButton,
                        action: addWords
                    )
                }

                Button {
                    showInfoPopover.toggle()
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
                .help("Vocabulary examples")
                .popover(isPresented: $showInfoPopover) {
                    VocabularyInfoPopover()
                }
            }
            .animation(.easeInOut(duration: 0.2), value: shouldShowAddButton)

            #if OKLABS
            if let limits = elevenLabsKeytermLimits {
                keytermUsage(limits: limits)
            }
            #endif

            if !vocabularyWords.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Button(action: toggleSort) {
                        HStack(spacing: 4) {
                            Text(String(localized: "Vocabulary Words (\(vocabularyWords.count))"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)

                            Image(systemName: sortIconName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Change sort order")

                    FlowLayout(spacing: 8) {
                        ForEach(sortedItems) { item in
                            VocabularyWordView(item: item) {
                                removeWord(item)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .padding(.top, 4)
            }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert("Vocabulary", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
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
        VStack(alignment: .leading, spacing: 16) {
            Text("How to use Vocabulary")
                .font(.headline)

            Text(
                "Vocabulary helps supported transcription models and AI enhancement preserve important names, technical terms, and unique spellings."
            )
            .font(.subheadline)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text("Add one entry at a time, or paste multiple entries separated by commas.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("Examples")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Text(verbatim: "Prakash, VoiceInk, SwiftData, WebSocket")
                .font(.callout)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.textBackgroundColor))
                .cornerRadius(6)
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

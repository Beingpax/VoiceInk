import SwiftData
import SwiftUI

struct WordReplacementView: View {
    @Query private var wordReplacements: [WordReplacement]
    @Environment(\.modelContext) private var modelContext
    let onEdit: (WordReplacement) -> Void
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var sortMode: WordReplacementSortMode = .originalAsc
    @State private var originalWord = ""
    @State private var replacementWord = ""
    @State private var showInfoPopover = false

    init(onEdit: @escaping (WordReplacement) -> Void) {
        self.onEdit = onEdit
        _sortMode = State(initialValue: DictionarySortService.shared.savedWordReplacementMode())
    }

    private var sortedReplacements: [WordReplacement] {
        DictionarySortService.shared.sortWordReplacements(wordReplacements, by: sortMode)
    }

    private var trimmedOriginal: String {
        originalWord.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedReplacement: String {
        replacementWord.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canAdd: Bool {
        !trimmedOriginal.isEmpty && !trimmedReplacement.isEmpty
            && !WordReplacementVariants.parse(trimmedOriginal).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            listHeader

            VStack(spacing: 0) {
                DictionaryComposerRow(canAdd: canAdd, addHelp: "Add word replacement", onAdd: addReplacement) {
                    TextField("", text: $originalWord, prompt: Text("Original text (use commas for multiple)"))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onSubmit { addReplacement() }
                        .labelsHidden()

                    Image(systemName: "arrow.right")
                        .foregroundStyle(AppTheme.Text.muted)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 10)

                    TextField("", text: $replacementWord, prompt: Text("Replacement text"))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onSubmit { addReplacement() }
                        .labelsHidden()
                }

                Divider()
                    .opacity(0.6)

                if wordReplacements.isEmpty {
                    DictionaryEmptyState(kind: .replacements)
                } else {
                    replacementRows
                }
            }
            .appGroupedCard()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert("Word Replacement", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    private var replacementRows: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(sortedReplacements.enumerated()), id: \.element.persistentModelID) {
                index, replacement in
                ReplacementRow(
                    original: replacement.originalText,
                    replacement: replacement.replacementText,
                    onDelete: { removeReplacement(replacement) },
                    onEdit: { onEdit(replacement) },
                    onRemoveSource: { source in
                        removeSource(source, from: replacement)
                    }
                )
                .overlay(alignment: .top) {
                    if index > 0 {
                        Divider()
                            .opacity(0.6)
                    }
                }
            }
        }
    }

    private var listHeader: some View {
        DictionaryListHeader(title: "Replacements", count: wordReplacements.count) {
            DictionaryInfoButton(isPresented: $showInfoPopover, help: "Word replacement examples") {
                WordReplacementInfoPopover()
            }
        } accessory: {
            if !wordReplacements.isEmpty {
                DictionarySortMenu<WordReplacementSortMode>(
                    selection: sortBinding,
                    options: [
                        (.originalAsc, "Original A–Z"),
                        (.originalDesc, "Original Z–A"),
                        (.replacementAsc, "Replacement A–Z"),
                        (.replacementDesc, "Replacement Z–A"),
                        (.newest, "Newest First"),
                        (.oldest, "Oldest First"),
                    ]
                )
            }
        }
    }

    private var sortBinding: Binding<WordReplacementSortMode> {
        Binding(
            get: { sortMode },
            set: { mode in
                sortMode = mode
                DictionarySortService.shared.saveWordReplacementMode(mode)
            }
        )
    }

    private func addReplacement() {
        let original = trimmedOriginal
        let replacement = trimmedReplacement
        guard !original.isEmpty, !replacement.isEmpty,
            !WordReplacementVariants.parse(original).isEmpty else { return }
        if let error = DictionaryService.addWordReplacement(
            original: original, replacement: replacement, existing: Array(wordReplacements), context: modelContext)
        {
            alertMessage = error
            showAlert = true
            return
        }
        originalWord = ""
        replacementWord = ""
    }

    private func removeReplacement(_ replacement: WordReplacement) {
        if let error = DictionaryService.removeWordReplacement(replacement, context: modelContext) {
            alertMessage = error
            showAlert = true
        }
    }

    private func removeSource(_ source: String, from replacement: WordReplacement) {
        let sources = WordReplacementVariants.parse(replacement.originalText)
        guard sources.contains(source) else { return }

        if let error = DictionaryService.removeWordReplacementSource(
            source,
            from: replacement,
            context: modelContext
        ) {
            alertMessage = error
            showAlert = true
            return
        }
        NotificationCenter.default.post(name: .wordReplacementsDidChange, object: nil)
    }
}

struct DictionaryListHeader<Info: View, Accessory: View>: View {
    let title: LocalizedStringKey
    let count: Int
    @ViewBuilder let info: () -> Info
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.secondary)

            Text(verbatim: "\(count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.muted)

            info()

            Spacer(minLength: 8)

            accessory()
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 24)
        .padding(.bottom, 7)
    }
}

struct DictionaryInfoButton<Content: View>: View {
    @Binding var isPresented: Bool
    let help: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
        }
        .buttonStyle(.borderless)
        .help(help)
        .popover(isPresented: $isPresented, content: content)
    }
}

struct DictionarySortMenu<Mode: Hashable>: View {
    @Binding var selection: Mode
    let options: [(Mode, LocalizedStringKey)]

    var body: some View {
        Menu {
            Picker("Sort", selection: $selection) {
                ForEach(options.indices, id: \.self) { index in
                    Text(options[index].1).tag(options[index].0)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 3) {
                Text("Sort:")
                if let current = options.first(where: { $0.0 == selection }) {
                    Text(current.1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
            }
            .font(.system(size: 11.5))
            .foregroundStyle(AppTheme.Text.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Change sort order")
    }
}

struct WordReplacementInfoPopover: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How to use Word Replacements")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                Text("Separate multiple originals with commas:")
                    .font(.subheadline)
                    .foregroundColor(AppTheme.Text.secondary)

                Text("Voicing, Voice ink, Voiceing")
                    .font(.callout)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.Surface.textBackground)
                    .cornerRadius(AppTheme.Radius.small)
            }

            Text("Scroll horizontally to view all phrases.")
                .font(.caption)
                .foregroundColor(AppTheme.Text.secondary)

            Divider()

            Text("Examples")
                .font(.subheadline)
                .foregroundColor(AppTheme.Text.secondary)

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original:")
                            .font(.caption)
                            .foregroundColor(AppTheme.Text.secondary)
                        Text("my website link")
                            .font(.callout)
                    }

                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundColor(AppTheme.Text.secondary)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Replacement:")
                            .font(.caption)
                            .foregroundColor(AppTheme.Text.secondary)
                        Text(verbatim: "https://tryvoiceink.com")
                            .font(.callout)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.Surface.textBackground)
                .cornerRadius(AppTheme.Radius.small)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original:")
                            .font(.caption)
                            .foregroundColor(AppTheme.Text.secondary)
                        Text("Voicing, Voice ink")
                            .font(.callout)
                    }

                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundColor(AppTheme.Text.secondary)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Replacement:")
                            .font(.caption)
                            .foregroundColor(AppTheme.Text.secondary)
                        Text("VoiceInk")
                            .font(.callout)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.Surface.textBackground)
                .cornerRadius(AppTheme.Radius.small)
            }
        }
        .padding()
        .frame(width: 380)
    }
}

struct ReplacementRow: View {
    let original: String
    let replacement: String
    let onDelete: () -> Void
    let onEdit: () -> Void
    let onRemoveSource: (String) -> Void

    @State private var isHovered = false

    private var sources: [String] {
        WordReplacementVariants.parse(original)
    }

    var body: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(sources, id: \.self) { source in
                        ReplacementSourcePill(
                            source: source,
                            showsRemoveButton: sources.count > 1
                        ) {
                            onRemoveSource(source)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(original)

            Image(systemName: "arrow.right")
                .foregroundStyle(AppTheme.Text.muted)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 10)

            ScrollView(.horizontal) {
                Text(replacement)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(replacement)

            Menu {
                Button("Edit", action: onEdit)
                Divider()
                Button("Delete", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .padding(.horizontal, ModelCatalogLayout.rowInset)
        .frame(minHeight: 44)
        .background(isHovered ? AppTheme.Surface.subtle : .clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onEdit)
        .accessibilityAction(named: Text("Edit"), onEdit)
        .contextMenu {
            Button("Edit", action: onEdit)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

private struct ReplacementSourcePill: View {
    let source: String
    let showsRemoveButton: Bool
    let onRemove: () -> Void

    var body: some View {
        DictionaryPill(
            onRemove: showsRemoveButton ? onRemove : nil,
            removeHelp: "Remove \(source) from Word Replacements",
            removeAccessibilityLabel: "Remove \(source) from Word Replacements"
        ) {
            Text(source)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

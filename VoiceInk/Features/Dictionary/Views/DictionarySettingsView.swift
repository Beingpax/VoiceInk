import SwiftData
import SwiftUI

struct DictionarySettingsView: View {
    @EnvironmentObject private var navigation: MainWindowNavigation
    @Query private var vocabularyWords: [VocabularyWord]
    @Query private var wordReplacements: [WordReplacement]
    @State private var selectedSection: DictionarySection = .replacements
    @State private var isSettingsPresented = false
    @State private var editingReplacement: WordReplacement?
    @AppStorage(AutoLearnSettings.hasFailureKey) private var hasAutoLearnFailure = false
    @AppStorage(AutoLearnSettings.isEnabledKey) private var isAutoLearnEnabled = false
    private let dictionaryInfoMessage: LocalizedStringKey =
        "Word Replacements run after transcription. Vocabulary helps supported transcription models and AI enhancement recognize names, technical terms, and unique spellings."

    enum DictionarySection: String, CaseIterable, Hashable {
        case replacements = "Word Replacements"
        case spellings = "Vocabulary"

        var title: LocalizedStringKey {
            switch self {
            case .replacements: return "Replacements"
            case .spellings: return "Vocabulary"
            }
        }

        var description: String {
            switch self {
            case .spellings:
                return String(
                    localized:
                        "Vocabulary helps supported transcription models and AI enhancement preserve important names, technical terms, and unique spellings."
                )
            case .replacements:
                return String(
                    localized:
                        "Word Replacements run after transcription to replace misheard words, phrases, abbreviations, or boilerplate text."
                )
            }
        }
    }

    private static let footerHeight: CGFloat = 34

    var body: some View {
        // Same frosted header and footer as History and AI Models; the content scrolls beneath both.
        ScrollView(.vertical) {
            selectedSectionContent
                .padding(.horizontal, ModelCatalogLayout.horizontalInset)
                .padding(.bottom, Self.footerHeight + QuickPanelMetrics.fadeLength + 12)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .quickPanelHeader(leadingBleed: SidebarLayout.trailingRadius) {
            VStack(spacing: 0) {
                headerSection
                scopeBar
            }
        }
        .overlay(alignment: .bottom) {
            QuickPanelScrollEdge(
                edge: .bottom,
                contentHeight: Self.footerHeight,
                leadingBleed: SidebarLayout.trailingRadius
            ) {
                footer
            }
        }
        .frame(minWidth: 600, minHeight: 500)
        .sidePanel(isPresented: $isSettingsPresented) {
            DictionarySettingsPanel {
                isSettingsPresented = false
            }
        }
        .sidePanel(
            isPresented: .init(
                get: { editingReplacement != nil },
                set: { if !$0 { editingReplacement = nil } }
            )
        ) {
            if let editingReplacement {
                EditReplacementPanel(replacement: editingReplacement) {
                    self.editingReplacement = nil
                }
                .id(editingReplacement.persistentModelID)
            }
        }
        .onChange(of: navigation.dictionarySectionRequest, initial: true) { _, section in
            guard let section else { return }
            navigation.dictionarySectionRequest = nil
            selectedSection = section
        }
        .onChange(of: navigation.dictionarySettingsRequested, initial: true) { _, requested in
            if requested {
                isSettingsPresented = true
                navigation.dictionarySettingsRequested = false
            }
        }
    }

    private var headerSection: some View {
        AppScreenHeader(
            title: "Dictionary",
            infoMessage: dictionaryInfoMessage,
            infoURL: DocsLink.autoLearnDictionary
        ) {
            HStack(spacing: 8) {
                if hasAutoLearnFailure {
                    GlassIconButton(
                        systemImage: "exclamationmark.triangle.fill",
                        help: "Dictionary Auto Learn failed",
                        tint: AppTheme.Status.warningStrong
                    ) {
                        isSettingsPresented = true
                    }
                }

                GlassIconButton(systemImage: "gearshape", help: "Dictionary Settings", isActive: isSettingsPresented) {
                    isSettingsPresented.toggle()
                }
            }
        }
    }

    private var scopeBar: some View {
        HStack(spacing: 6) {
            ForEach(DictionarySection.allCases, id: \.self) { section in
                CatalogScopePill(
                    title: section.title,
                    count: count(for: section),
                    isSelected: selectedSection == section
                ) {
                    selectedSection = section
                }
                .help(section.description)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, ModelCatalogLayout.horizontalInset)
        .padding(.bottom, 14)
    }

    private func count(for section: DictionarySection) -> Int {
        switch section {
        case .replacements: return wordReplacements.count
        case .spellings: return vocabularyWords.count
        }
    }

    @ViewBuilder
    private var selectedSectionContent: some View {
        switch selectedSection {
        case .spellings:
            VocabularyView()
        case .replacements:
            WordReplacementView { editingReplacement = $0 }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Text("\(wordReplacements.count) replacements")
            Text("\(vocabularyWords.count) words")
            Text(isAutoLearnEnabled ? String(localized: "Auto-Learn on") : String(localized: "Auto-Learn off"))
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .padding(.horizontal, ModelCatalogLayout.horizontalInset)
        .frame(height: Self.footerHeight)
    }
}

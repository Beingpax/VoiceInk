import SwiftUI

struct DictionaryEmptyState: View {
    enum Kind {
        case vocabulary
        case replacements
    }

    let kind: Kind

    private var symbol: String {
        switch kind {
        case .vocabulary: return "character.book.closed"
        case .replacements: return "arrow.left.arrow.right"
        }
    }

    private var title: LocalizedStringKey {
        switch kind {
        case .vocabulary: return "No vocabulary yet"
        case .replacements: return "No replacements yet"
        }
    }

    private var message: LocalizedStringKey {
        switch kind {
        case .vocabulary:
            return "Add names, brands, and technical terms so they’re spelled right every time."
        case .replacements:
            return "Fix words that are often misheard, or expand a short phrase into longer text."
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(AppTheme.Sidebar.dictionary)
                .frame(width: 46, height: 46)
                .background(Circle().fill(AppTheme.Sidebar.dictionary.opacity(0.12)))
                .padding(.bottom, 12)
                .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.Text.primary)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
                .padding(.top, 5)

            example
                .padding(.top, 14)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var example: some View {
        switch kind {
        case .vocabulary:
            HStack(spacing: 6) {
                ForEach(["VoiceInk", "SwiftData", "Kubernetes"], id: \.self) { word in
                    DictionaryExampleChip(text: word)
                }
            }
        case .replacements:
            HStack(spacing: 8) {
                DictionaryExampleChip(text: "voice ink")
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.muted)
                Text(verbatim: "VoiceInk")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
        }
    }
}

private struct DictionaryExampleChip: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 12))
            .foregroundStyle(AppTheme.Text.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .overlay(
                Capsule()
                    .strokeBorder(AppTheme.Border.control, style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
            )
    }
}

struct DictionaryComposerRow<Fields: View>: View {
    let canAdd: Bool
    let addHelp: LocalizedStringKey
    let onAdd: () -> Void
    @ViewBuilder let fields: () -> Fields

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(canAdd ? AppTheme.Accent.primary : AppTheme.Text.muted)
                .accessibilityHidden(true)

            fields()

            Button(action: onAdd) {
                Text("Add")
                    .fontWeight(.semibold)
            }
            .glassPrimaryButton()
            .fixedSize()
            .disabled(!canAdd)
            .help(addHelp)
        }
        .padding(.leading, ModelCatalogLayout.rowInset + 2)
        .padding(.trailing, ModelCatalogLayout.rowInset)
        .frame(minHeight: 48)
    }
}

extension View {
    func dictionaryInfoText() -> some View {
        font(.system(size: 12))
            .foregroundStyle(AppTheme.Text.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    func dictionaryInfoLabel() -> some View {
        font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
    }

    func dictionaryExampleBox() -> some View {
        font(.system(size: 12.5))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.Surface.subtle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct DictionaryLearnMoreLink: View {
    var body: some View {
        if let url = URL(string: DocsLink.vocabularyOrReplacement) {
            Link("Learn more", destination: url)
                .font(.system(size: 12, weight: .medium))
        }
    }
}

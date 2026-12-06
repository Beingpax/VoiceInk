import SwiftUI

enum DashboardHeroHeadline {
    case calculatingProgress
    case startRecordingProgress
    case savedTime(String)
}

/// The Home hero: time saved, the book comparison and Insights, as a bento tile like the ones below it.
struct DashboardHeroCard: View {
    let isLocked: Bool
    let headline: DashboardHeroHeadline
    let subtext: String
    let actionTitle: LocalizedStringKey
    let actionIcon: String
    let canViewInsights: Bool
    let actionHelp: String
    let actionAccessibilityLabel: String
    let onViewInsights: () -> Void

    /// The blue of "Dictation" in the Modes tile.
    private static let accent = AppTheme.Dashboard.accentText
    private static let marker = "\u{FFFC}"

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                if isLocked {
                    lockedPrompt
                } else {
                    headlineView

                    Text(subtext)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .frame(maxWidth: 620, alignment: .leading)
                }
            }

            Spacer(minLength: 0)

            actionButton
        }
        // The tiles' inset, so the text lines up with theirs.
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppGroupedCardBackground(cornerRadius: AppTheme.Radius.xlarge))
    }

    // MARK: - Headline

    @ViewBuilder
    private var headlineView: some View {
        switch headline {
        case .savedTime(let value):
            // "You have saved" over a big "2h 7m with VoiceInk", like the tiles' label over their figure.
            let parts = savedParts(value)
            VStack(alignment: .leading, spacing: 0) {
                if !parts.lead.isEmpty {
                    Text(verbatim: parts.lead)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AppTheme.Text.secondary)
                }
                DashboardHomeFigure(
                    value: value,
                    unit: parts.trail.isEmpty ? nil : parts.trail,
                    size: DisplayFontSize.large,
                    color: Self.accent,
                    unitColor: AppTheme.Text.primary
                )
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("You have saved \(value) with VoiceInk"))
            .accessibilityAddTraits(.isHeader)
        case .calculatingProgress, .startRecordingProgress:
            Text(progressSentence)
        }
    }

    /// The words before and after the saved time, from the one translated sentence.
    private func savedParts(_ value: String) -> (lead: String, trail: String) {
        let line = String(localized: "You have saved \(Self.marker) with VoiceInk")
        let parts = line.components(separatedBy: Self.marker)
        guard parts.count == 2 else { return ("", line) }
        return (
            parts[0].trimmingCharacters(in: .whitespaces),
            parts[1].trimmingCharacters(in: .whitespaces)
        )
    }

    private var progressSentence: AttributedString {
        let highlightedValue = String(localized: "VoiceInk progress")
        var text: AttributedString
        if case .calculatingProgress = headline {
            text = AttributedString(localized: "Calculating \(highlightedValue).")
        } else {
            text = AttributedString(localized: "Start recording to build \(highlightedValue).")
        }

        text.font = .system(size: 23, weight: .bold, design: .rounded)
        text.foregroundColor = AppTheme.Text.primary

        if let range = text.range(of: highlightedValue) {
            text[range].font = .system(size: 30, weight: .black, design: .rounded)
            text[range].foregroundColor = Self.accent
        }

        return text
    }

    private var lockedPrompt: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Self.accent)
                .frame(width: 42, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Self.accent.opacity(0.12))
                )

            Text("Continue using VoiceInk to unlock stats and insights.")
                .font(.system(size: 26, weight: .black, design: .rounded))
                .foregroundStyle(AppTheme.Text.primary)
                .frame(maxWidth: 540, alignment: .leading)
        }
    }

    // MARK: - Insights button

    private static let buttonCornerRadius: CGFloat = 12
    /// The blue of the tiles' bars.
    private static let buttonFill = AppTheme.Dashboard.blue

    private var actionButton: some View {
        Button(action: onViewInsights) {
            HStack(spacing: 9) {
                Text(actionTitle)
                    .lineLimit(1)
                Image(systemName: actionIcon)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(canViewInsights ? Color.white : AppTheme.Text.secondary)
            .padding(.horizontal, 18)
            .frame(minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: Self.buttonCornerRadius, style: .continuous)
                    .fill(canViewInsights ? Self.buttonFill : AppTheme.Text.secondary.opacity(0.1))
            )
            .shadow(color: canViewInsights ? Self.buttonFill.opacity(0.18) : .clear, radius: 5, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: Self.buttonCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canViewInsights)
        .help(actionHelp)
        .accessibilityLabel(Text(actionAccessibilityLabel))
        .fixedSize()
    }
}

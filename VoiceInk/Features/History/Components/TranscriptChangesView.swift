import SwiftUI

/// Line-by-line diff between two versions of a transcript, with a Removed/Added legend.
struct TranscriptChangesView: View {
    let changes: [HistoryDiffLine]
    var isFinal: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(changes) { line in
                    diffRow(line)
                }
            }
            .textSelection(.enabled)
            .padding(.top, isFinal ? 2 : 0)

            HStack(spacing: 14) {
                legend(AppTheme.Status.error, "Removed")
                legend(AppTheme.Status.positive, "Added")
            }
        }
    }

    private func diffRow(_ line: HistoryDiffLine) -> some View {
        let tint: Color? = switch line.kind {
        case .removed: AppTheme.Status.error
        case .added: AppTheme.Status.positive
        case .same, .changed: nil
        }
        let marker = switch line.kind {
        case .removed: "−"
        case .added: "+"
        case .same, .changed: ""
        }
        let isBlank = line.text.characters.allSatisfy(\.isWhitespace)
        // A blank line keeps its height; a blank added or removed line shows where the break was.
        let text: AttributedString = isBlank ? AttributedString(tint == nil ? " " : "¶") : line.text

        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: marker)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint ?? .clear)
                .frame(width: 8)
                .accessibilityHidden(true)

            Text(text)
                .font(.system(size: isFinal ? 14 : 13))
                .lineSpacing(isFinal ? 4 : 3)
                .foregroundStyle(
                    line.kind == .removed || isBlank || !isFinal ? AppTheme.Text.secondary : AppTheme.Text.primary
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                .fill((tint ?? .clear).opacity(0.09))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(diffAccessibilityLabel(line))
    }

    private func diffAccessibilityLabel(_ line: HistoryDiffLine) -> Text {
        let text = Text(String(line.text.characters))
        switch line.kind {
        case .removed: return Text("Removed") + Text(verbatim: ": ") + text
        case .added: return Text("Added") + Text(verbatim: ": ") + text
        case .same, .changed: return text
        }
    }

    private func legend(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color.opacity(0.28))
                .frame(width: 10, height: 10)
            Text(label)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(AppTheme.Text.muted)
    }
}

struct JournalLink: View {
    let title: LocalizedStringKey
    let systemImage: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovered = false

    init(_ title: LocalizedStringKey, systemImage: String, isActive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isActive = isActive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 13)
                Text(title)
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(isHovered || isActive ? AppTheme.Text.primary : AppTheme.Text.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

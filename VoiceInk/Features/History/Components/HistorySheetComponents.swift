import SwiftUI

struct HistorySheetHeader: View {
    let transcription: Transcription
    let onNewer: (() -> Void)?
    let onOlder: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HistoryModeBadge(transcription: transcription, size: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: HistoryFormat.detailTitle(for: transcription))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)

                Text(verbatim: HistoryFormat.detailSubtitle(for: transcription))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if transcription.historyEntryState.isProblem {
                HistoryStatePill(state: transcription.historyEntryState)
            }

            HistoryInfoButton(transcription: transcription)

            HStack(spacing: 0) {
                roundButton(systemImage: "chevron.left", help: "Newer recording", action: onNewer)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Rectangle()
                    .fill(AppTheme.Border.subtle)
                    .frame(width: 1, height: 16)
                roundButton(systemImage: "chevron.right", help: "Older recording", action: onOlder)
                    .keyboardShortcut(.rightArrow, modifiers: [])
            }
            .background(Capsule().fill(AppTheme.Surface.controlActive))

            roundButton(systemImage: "xmark", help: "Close", action: onClose)
                .background(Circle().fill(AppTheme.Surface.controlActive))
        }
    }

    private func roundButton(systemImage: String, help: LocalizedStringKey, action: (() -> Void)?) -> some View {
        Button {
            action?()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(AppTheme.Text.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .opacity(action == nil ? 0.35 : 1)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct HistorySheetSurface: ViewModifier {
    static let horizontalInset: CGFloat = 18
    private let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.xlarge, style: .continuous)

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    AppSurfaceBackground()
                    AppTheme.GroupedCard.fill
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
            // Outside the clip so the shadow shows.
            .background {
                shape
                    .fill(AppTheme.Surface.window)
                    .shadow(color: AppTheme.Shadow.lifted, radius: 30, y: 14)
            }
            .padding(.top, 46)
            .padding(.horizontal, Self.horizontalInset)
            .padding(.bottom, 18)
    }
}

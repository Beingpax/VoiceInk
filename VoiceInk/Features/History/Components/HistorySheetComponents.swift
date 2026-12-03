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

            HStack(spacing: 6) {
                GlassIconButton(systemImage: "chevron.left", help: "Newer recording") { onNewer?() }
                    .disabled(onNewer == nil)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                GlassIconButton(systemImage: "chevron.right", help: "Older recording") { onOlder?() }
                    .disabled(onOlder == nil)
                    .keyboardShortcut(.rightArrow, modifiers: [])
            }

            GlassCloseButton(action: onClose)
        }
    }
}

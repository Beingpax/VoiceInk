import SwiftUI

/// Recent Transcripts on the Dashboard, drawn with the same rows and card as the History page.
/// Clicking one opens it in the History detail sheet.
struct DashboardTranscriptCards: View {
    let transcriptions: [Transcription]
    let onOpen: (Transcription) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recent Transcripts")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)

            HistoryDayGroup {
                ForEach(Array(transcriptions.enumerated()), id: \.element.id) { index, transcription in
                    HistoryTranscriptRow(
                        transcription: transcription,
                        showsSeparator: index > 0,
                        onTap: { onOpen(transcription) },
                        onOpen: { onOpen(transcription) }
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

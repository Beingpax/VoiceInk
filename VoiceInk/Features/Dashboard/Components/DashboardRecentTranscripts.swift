import SwiftUI

/// The last few recordings, drawn with History's rows; clicking one opens the History detail sheet.
struct DashboardRecentTranscripts: View {
    let transcriptions: [Transcription]
    let onOpen: (Transcription) -> Void
    let onViewAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent Transcripts")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 8)

                Button(action: onViewAll) {
                    HStack(spacing: 3) {
                        Text("View All")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.callout.weight(.medium))
                }
                .buttonStyle(.link)
                .help(Text("History"))
            }
            .padding(.horizontal, 6)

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

import SwiftUI

/// The History list: recordings grouped by day. Clicking a row opens it; clicking its icon selects it.
struct HistoryInboxList: View {
    let transcriptions: [Transcription]
    let selectedTranscriptions: Set<Transcription>
    let hasMoreContent: Bool
    let isLoading: Bool
    let modeOptions: [HistoryModeOption]
    let isLoadingModes: Bool
    @Binding var selectedMode: String?
    let hasSearchQuery: Bool
    let onOpen: (Transcription) -> Void
    let onToggleCheck: (Transcription) -> Void
    let onDelete: (Transcription) -> Void
    let onLoadMore: () -> Void

    var body: some View {
        let sections = HistoryDaySection.sections(for: transcriptions)
        let isSelecting = !selectedTranscriptions.isEmpty

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                // Shown while modes load too, so the list doesn't jump when they arrive.
                if !modeOptions.isEmpty || (isLoadingModes && !transcriptions.isEmpty) {
                    HistoryModeFilterBar(options: modeOptions, selection: $selectedMode)
                        .padding(.bottom, 14)
                }

                if transcriptions.isEmpty && !isLoading {
                    emptyMessage
                }

                ForEach(sections) { section in
                    HistoryDayHeading(section: section)

                    HistoryDayGroup {
                        ForEach(Array(section.items.enumerated()), id: \.element.id) { index, transcription in
                            HistoryTranscriptRow(
                                transcription: transcription,
                                showsSeparator: index > 0,
                                isSelected: selectedTranscriptions.contains(transcription),
                                isSelecting: isSelecting,
                                onToggleCheck: { onToggleCheck(transcription) },
                                onDelete: { onDelete(transcription) },
                                onTap: { onOpen(transcription) },
                                onOpen: { onOpen(transcription) }
                            )
                            .id(transcription.id)
                        }
                    }
                    .padding(.bottom, 20)
                }

                if hasMoreContent && !transcriptions.isEmpty {
                    HistoryLoadMoreButton(
                        shownCount: transcriptions.count,
                        isLoading: isLoading,
                        action: onLoadMore
                    )
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, HistoryLayout.listTopInset + 2)
            .padding(.bottom, HistoryLayout.listBottomInset)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyMessage: some View {
        VStack(spacing: 8) {
            Image(systemName: hasSearchQuery ? "magnifyingglass" : "text.bubble")
                .font(.system(size: 26))
                .foregroundStyle(AppTheme.Text.muted)
            Text(emptyTitle)
                .font(.system(size: 14, weight: .medium))
            Text(emptyDetail)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
    }

    private var emptyTitle: LocalizedStringKey {
        if hasSearchQuery { return "No matching transcriptions" }
        if selectedMode != nil { return "Nothing recorded in this mode" }
        return "No transcriptions yet"
    }

    private var emptyDetail: LocalizedStringKey {
        if hasSearchQuery { return "Try another search term." }
        if selectedMode != nil { return "Pick another mode, or All." }
        return "Your transcription history will appear here"
    }
}

// MARK: - Mode Filter

/// A row of mode pills that scrolls sideways when there are many modes.
private struct HistoryModeFilterBar: View {
    let options: [HistoryModeOption]
    @Binding var selection: String?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                pill(isSelected: selection == nil) {
                    selection = nil
                } label: {
                    Text("All")
                }

                ForEach(options) { option in
                    pill(isSelected: selection == option.name) {
                        selection = selection == option.name ? nil : option.name
                    } label: {
                        if let icon = option.icon {
                            ModeIconView(
                                icon: icon,
                                size: icon.kind == .emoji ? 12 : 10.5,
                                color: selection == option.name ? AppTheme.Surface.window : AppTheme.Text.secondary
                            )
                        }
                        Text(option.name)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
        // Fade the right edge so pills that don't fit trail off instead of being cut.
        .mask {
            LinearGradient(
                stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    private func pill<Label: View>(
        isSelected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                label()
            }
            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? AppTheme.Surface.window : AppTheme.Text.secondary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(isSelected ? AppTheme.Text.primary : AppTheme.Surface.controlActive))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Load More

private struct HistoryLoadMoreButton: View {
    let shownCount: Int
    let isLoading: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 8) {
            Button(action: action) {
                HStack(spacing: 7) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    Text(isLoading ? "Loading…" : "Load more")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.primary)
                .padding(.horizontal, 18)
                .frame(height: 32)
                .background {
                    Capsule()
                        .fill(isHovered ? AppTheme.Insights.elevated : AppTheme.Surface.controlActive)
                        .overlay(Capsule().strokeBorder(AppTheme.Border.subtle, lineWidth: 1))
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .onHover { isHovered = $0 }

            Text(String(format: String(localized: "Showing the latest %lld"), Int64(shownCount)))
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.Text.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

import SwiftUI

struct QuickHistoryView: View {
    @ObservedObject var viewModel: QuickHistoryViewModel
    let onPaste: (Transcription) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isSearchFocused: Bool

    private var hasSearchQuery: Bool {
        !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.isShowingDetail {
                detailView
            } else {
                historyView
            }
        }
        .frame(width: 680, height: 470)
        .background {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            AppTheme.Surface.window.opacity(0.50)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(AppTheme.Border.control.opacity(0.55), lineWidth: 1)
        }
        .onAppear {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.isShowingDetail) { _, isShowingDetail in
            isSearchFocused = !isShowingDetail
            if !isShowingDetail {
                viewModel.isShowingInfo = false
            }
        }
    }

    private var historyView: some View {
        QuickPanelScaffold {
            if viewModel.filteredTranscriptions.isEmpty {
                HistoryEmptyState(
                    hasSearchQuery: hasSearchQuery,
                    emptyMessage: "Your recent transcriptions will appear here."
                )
            } else {
                resultsList
            }
        } header: {
            searchHeader
        } footer: {
            keyboardHints
        }
    }

    private var searchHeader: some View {
        HistorySearchHeader(
            searchText: $viewModel.searchText,
            searchFocus: $isSearchFocused,
            isSearching: viewModel.isSearching
        ) {
            HistoryWindowDragArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            QuickPanelEscapeButton(help: "Dismiss", action: onDismiss)
        }
    }

    /// The same rows and day cards as the History page. A click highlights a row, a double-click
    /// pastes it, and ⌘↵ (or Open Details in its right-click menu) opens it.
    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(HistoryDaySection.sections(for: viewModel.filteredTranscriptions)) { section in
                        HistoryDayHeading(section: section)

                        HistoryDayGroup {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, transcription in
                                HistoryTranscriptRow(
                                    transcription: transcription,
                                    showsSeparator: index > 0,
                                    isHighlighted: viewModel.selectedID == transcription.id,
                                    onPaste: { onPaste(transcription) },
                                    onTap: { viewModel.selectedID = transcription.id },
                                    onOpen: { openDetail(transcription) }
                                )
                                .id(transcription.id)
                            }
                        }
                        .padding(.bottom, 16)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, HistoryLayout.listTopInset)
                .padding(.bottom, HistoryLayout.listBottomInset)
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: viewModel.keyboardSelectionID) { _, selectedID in
                guard let selectedID else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                    proxy.scrollTo(selectedID, anchor: .center)
                }
            }
        }
    }

    private func openDetail(_ transcription: Transcription) {
        viewModel.selectedID = transcription.id
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            viewModel.isShowingDetail = true
        }
    }

    /// The same detail as the History page, framed for the panel: a back button instead of
    /// previous / next and close, and Paste as the main action.
    @ViewBuilder
    private var detailView: some View {
        if let transcription = viewModel.selectedTranscription {
            HistoryTranscriptDetail(
                transcription: transcription,
                chrome: .panel(onBack: {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        viewModel.isShowingDetail = false
                    }
                }),
                onPaste: { onPaste(transcription) },
                onTranscriptionUpdated: { viewModel.reload(selecting: $0) }
            )
            .id(transcription.id)
        }
    }

    private var keyboardHints: some View {
        HStack(spacing: 10) {
            HistoryCommandButton("Details", shortcut: "⌘↵") {
                if viewModel.selectedTranscription != nil {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        viewModel.isShowingDetail = true
                    }
                }
            }

            Spacer()

            HistoryCommandButton("Paste Text", shortcut: "↵") {
                if let transcription = viewModel.selectedTranscription {
                    onPaste(transcription)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: HistoryLayout.actionBarHeight)
    }
}

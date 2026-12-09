import SwiftUI

enum HistoryDetailPresentation {
    case mainWindow
    case quickPanel
}

struct TranscriptionDetailView: View {
    let transcription: Transcription
    @Binding var isInfoPresented: Bool
    let onBack: () -> Void
    let onTranscriptionUpdated: (Transcription) -> Void
    var presentation: HistoryDetailPresentation = .mainWindow
    var onPaste: (() -> Void)? = nil

    private var audioURL: URL? { transcription.availableHistoryAudioURL }
    private var playbackURL: URL? { presentation == .mainWindow ? audioURL : nil }
    private var rendersMarkdown: Bool { presentation == .mainWindow }

    private var footerHeight: CGFloat {
        QuickPanelMetrics.footerHeight
            + (playbackURL == nil ? 0 : HistoryLayout.playerHeight + HistoryLayout.playerSpacing)
    }

    var body: some View {
        QuickPanelScaffold(
            footerHeight: footerHeight,
            inheritsContentBackground: presentation == .mainWindow
        ) {
            ScrollView {
                transcriptionContent
                    .padding(.horizontal, HistoryLayout.detailInset)
                    .padding(.top, HistoryLayout.detailTopInset)
                    .padding(.bottom, footerHeight + HistoryLayout.detailBottomSpacing)
            }
            .scrollIndicators(.never)
        } header: {
            header
        } footer: {
            footer
        }
        .id(transcription.id)
        .sidePanel(isPresented: $isInfoPresented, dismissOnExitCommand: false) {
            TranscriptionInfoSidePanel(transcription: transcription) {
                isInfoPresented = false
            }
            .id(transcription.id)
        }
    }

    @ViewBuilder
    private var header: some View {
        if presentation == .mainWindow {
            AppWindowToolbar { headerContent }
        } else {
            HStack(spacing: 12) { headerContent }
                .padding(.horizontal, HistoryLayout.headerInset).frame(height: 52)
        }
    }

    private var headerContent: some View {
        Group {
            AppIconButton(systemName: "chevron.left", help: "Back to history", action: onBack)
                .keyboardShortcut("[", modifiers: .command)

            Text(transcription.timestamp, format: .dateTime.day().month(.wide).hour().minute())
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)

            Spacer()

            if presentation == .quickPanel {
                HistoryWindowDragArea().frame(width: 120).frame(maxHeight: .infinity)
            }
        }
    }

    /// The model's own output, when filtering, vocabulary, formatting or replacements changed it.
    private var modelOutput: String? {
        guard transcription.transcriptionStatus != TranscriptionStatus.failed.rawValue else { return nil }
        return transcription.rawText
    }

    private var transcriptionContent: some View {
        let enhancementText = transcription.historyEnhancementDetailText
        let modelOutput = modelOutput

        return VStack(alignment: .leading, spacing: 12) {
            if let enhancementText {
                HistoryTranscriptionTextCard(
                    text: enhancementText,
                    title: "Enhanced",
                    surface: AppTheme.Surface.control,
                    rendersMarkdown: rendersMarkdown,
                    changes: { HistoryTextDiff.lines(from: transcription.text, to: enhancementText) }
                )
            }

            HistoryTranscriptionTextCard(
                text: transcription.text,
                title: modelOutput != nil ? "Processed" : (enhancementText == nil ? nil : "Original"),
                rendersMarkdown: rendersMarkdown,
                changes: modelOutput.map { output -> () -> [HistoryDiffLine] in
                    { HistoryTextDiff.lines(from: output, to: transcription.text) }
                }
            )
        }
    }

    private var footer: some View {
        VStack(spacing: HistoryLayout.playerSpacing) {
            if let playbackURL {
                HistoryAudioPlayer(url: playbackURL)
                    .padding(.horizontal, HistoryLayout.detailInset)
            }

            HistoryDetailActionBar(
                transcription: transcription,
                audioURL: audioURL,
                isInfoPresented: isInfoPresented,
                onToggleInfo: { isInfoPresented.toggle() },
                onTranscriptionUpdated: onTranscriptionUpdated,
                onPaste: onPaste
            )
        }
        .frame(height: footerHeight)
    }
}

private struct HistoryTranscriptionTextCard: View {
    let text: String
    var title: LocalizedStringKey? = nil
    var surface = AppTheme.Surface.window
    var rendersMarkdown = true
    /// Compares this text with the step before it; computed only when shown.
    var changes: (() -> [HistoryDiffLine])? = nil

    @State private var shownChanges: [HistoryDiffLine]?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 12) {
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.secondary)

                    Spacer()
                    changesButton
                    copyButton
                }
            }

            HStack(alignment: .top, spacing: 12) {
                Group {
                    if let shownChanges {
                        TranscriptChangesView(changes: shownChanges, isFinal: false)
                    } else {
                        textContent
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if title == nil {
                    copyButton
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(HistoryCardBackground(surface: surface))
        .onChange(of: text) { _, _ in shownChanges = nil }
    }

    private var copyButton: some View {
        CopyIconButton(textToCopy: text, accessibilityLabel: "Copy text")
    }

    @ViewBuilder
    private var changesButton: some View {
        if let changes {
            Button(shownChanges == nil ? "Show changes" : "Hide changes") {
                shownChanges = shownChanges == nil ? changes() : nil
            }
            .buttonStyle(.link)
            .font(.system(size: 11, weight: .medium))
        }
    }

    private var textContent: some View {
        Group {
            if rendersMarkdown {
                MarkdownContentView(text, fontSize: 14, foregroundColor: AppTheme.Text.primary)
            } else {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.Text.primary)
                    .textSelection(.enabled)
            }
        }
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
    }
}

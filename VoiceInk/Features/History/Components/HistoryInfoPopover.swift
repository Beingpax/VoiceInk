import SwiftUI

/// The ⓘ button in the History detail header. It opens a popover with the recording's details
/// and the AI request, so they're one click away without taking room in the timeline.
struct HistoryInfoButton: View {
    let transcription: Transcription
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(isPresented ? AppTheme.Surface.window : AppTheme.Text.secondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(isPresented ? AppTheme.Text.primary : AppTheme.Surface.controlActive))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("i", modifiers: .command)
        .help("Details (⌘I)")
        .accessibilityLabel("Details")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            HistoryInfoPopover(transcription: transcription)
        }
    }
}

/// Details (length, models and their times, mode, prompt, audio file) and the AI request,
/// which starts folded.
struct HistoryInfoPopover: View {
    let transcription: Transcription

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsRequest = false

    private var systemMessage: String? {
        transcription.aiRequestSystemMessage.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var userMessage: String? {
        transcription.aiRequestUserMessage.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var tokenEstimate: Int? {
        EstimatedTokenCounter.count(in: [systemMessage, userMessage])
    }

    /// The whole request as one text, labelled the same way the old info panel copied it.
    private var fullRequestText: String {
        var parts: [String] = []
        if let systemMessage {
            parts.append("System Prompt:\n\(systemMessage)")
        }
        if let userMessage {
            parts.append("User Message:\n\(userMessage)")
        }
        return parts.joined(separator: "\n\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Details")
                VStack(spacing: 0) {
                    detailRows
                }
                .background(AppCardBackground(cornerRadius: 10))
            }

            if systemMessage != nil || userMessage != nil {
                requestSection
            }
        }
        .padding(14)
        .frame(width: 340)
        .popoverAppAppearance()
    }

    // MARK: - Details

    @ViewBuilder
    private var detailRows: some View {
        let rows = detailItems
        ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .frame(width: 16)
                Text(item.label)
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 12)
                Text(item.value)
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .overlay(alignment: .top) {
                if index > 0 {
                    Rectangle()
                        .fill(AppTheme.Border.subtle)
                        .frame(height: 1)
                }
            }
        }

        if let audioURL = transcription.availableHistoryAudioURL {
            HStack(spacing: 9) {
                Image(systemName: "folder")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .frame(width: 16)
                Text("Audio file")
                    .foregroundStyle(AppTheme.Text.secondary)
                Spacer(minLength: 12)
                Button("Show in Finder") {
                    HistoryDetailActions.revealInFinder(audioURL)
                }
                .buttonStyle(.link)
                .fontWeight(.semibold)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .overlay(alignment: .top) {
                if !rows.isEmpty {
                    Rectangle()
                        .fill(AppTheme.Border.subtle)
                        .frame(height: 1)
                }
            }
        }
    }

    private struct DetailItem {
        let icon: String
        let label: LocalizedStringKey
        let value: String
    }

    /// Rows without a value are left out.
    private var detailItems: [DetailItem] {
        var items: [DetailItem] = []
        func add(_ icon: String, _ label: LocalizedStringKey, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            items.append(DetailItem(icon: icon, label: label, value: value))
        }
        add("hourglass", "Length", transcription.duration > 0 ? HistoryFormat.clock(transcription.duration) : nil)
        add("cpu", "Transcription model", transcription.transcriptionModelName)
        add("clock", "Transcription time", transcription.transcriptionDuration?.formatTiming())
        add("sparkles", "Enhancement model", transcription.aiEnhancementModelName)
        add("clock", "Enhancement time", transcription.enhancementDuration?.formatTiming())
        add("bolt", "Mode", transcription.modeName)
        add("text.bubble", "Prompt", transcription.promptName)
        return items
    }

    // MARK: - AI Request

    private var requestSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The header folds the section; the copy button beside it copies the whole request.
            HStack(spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        showsRequest.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .rotationEffect(.degrees(showsRequest ? 90 : 0))
                            .frame(width: 10)
                        Text("AI Request")
                            .fontWeight(.semibold)
                            .foregroundStyle(AppTheme.Text.primary)
                        if let tokenEstimate {
                            Text(String(format: String(localized: "· about %@ tokens"), tokenEstimate.formatted()))
                                .foregroundStyle(AppTheme.Text.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                    }
                    .font(.system(size: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(showsRequest ? "Hides the AI request." : "Shows the AI request.")

                CopyIconButton(textToCopy: fullRequestText, accessibilityLabel: "Copy AI request")
                    .scaleEffect(0.85)
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 5)

            if showsRequest {
                VStack(alignment: .leading, spacing: 12) {
                    if let systemMessage {
                        requestMessage("System prompt", systemMessage)
                    }
                    if let userMessage {
                        requestMessage("User message", userMessage)
                    }
                }
                .padding(10)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(AppTheme.Border.subtle)
                        .frame(height: 1)
                }
                .transition(.opacity)
            }
        }
        .background(AppCardBackground(cornerRadius: 10))
    }

    private func requestMessage(_ title: LocalizedStringKey, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(AppTheme.Text.muted)

            // Long messages scroll inside a fixed height so the popover stays a sensible size.
            if text.count > 500 {
                ScrollView {
                    messageText(text)
                }
                .frame(height: 140)
                .scrollIndicators(.automatic)
            } else {
                messageText(text)
            }
        }
    }

    private func messageText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .lineSpacing(2)
            .foregroundStyle(AppTheme.Text.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            .padding(.horizontal, 4)
    }
}

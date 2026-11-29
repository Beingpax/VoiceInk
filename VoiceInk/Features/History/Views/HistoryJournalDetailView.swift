import SwiftData
import SwiftUI

/// The History detail: a sheet over the cards with a short, quiet timeline.
///
/// Each step is one line (recorded, transcribed, enhanced). Only the final text is shown in
/// full; the original and the exact changes are one click away. Transcribe again and enhance
/// again sit in the step they redo. The ⓘ button in the header opens the full details and
/// the AI request.
struct HistoryJournalDetailView: View {
    let transcription: Transcription
    let onClose: () -> Void
    let onNewer: (() -> Void)?
    let onOlder: (() -> Void)?
    let onTranscriptionUpdated: (Transcription) -> Void

    var body: some View {
        // The layer behind the sheet belongs to the page that shows it, so it fades with the sheet.
        HistoryTranscriptDetail(
            transcription: transcription,
            chrome: .sheet(onNewer: onNewer, onOlder: onOlder, onClose: onClose),
            onTranscriptionUpdated: onTranscriptionUpdated
        )
        .id(transcription.id)
        .frame(maxWidth: 660)
        .modifier(HistorySheetSurface())
    }
}

/// What surrounds the detail: the floating sheet (History, Dashboard) with previous / next and
/// close, or the Quick History panel with a back button.
enum HistoryDetailChrome {
    case sheet(onNewer: (() -> Void)?, onOlder: (() -> Void)?, onClose: () -> Void)
    case panel(onBack: () -> Void)
}

/// The detail itself, shared by History, the Dashboard and Quick History. With `onPaste` (Quick
/// History) Paste becomes the main button and Copy sits beside it.
struct HistoryTranscriptDetail: View {
    let transcription: Transcription
    let chrome: HistoryDetailChrome
    var onPaste: (() -> Void)? = nil
    let onTranscriptionUpdated: (Transcription) -> Void

    @EnvironmentObject private var engine: VoiceInkEngine
    @EnvironmentObject private var enhancementService: AIEnhancementService
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var actions = HistoryDetailActions()
    @ObservedObject private var modeManager = ModeManager.shared

    @State private var showsOriginal = false
    @State private var showsChanges = false
    @State private var changes: AttributedString?
    @State private var words: Int?
    @State private var didCopy = false
    @State private var didCopyOriginal = false
    @State private var isShowingModes = false
    @State private var isShowingPrompts = false

    private var state: HistoryEntryState { transcription.historyEntryState }
    private var audioURL: URL? { transcription.availableHistoryAudioURL }
    private var enhancedText: String? { transcription.historyEnhancementDetailText }
    /// Transcription itself failed or was canceled (enhancement failures have their own step).
    private var transcriptionFailed: Bool { state == .failed || state == .canceled }

    private var animation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.16)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            hairline

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    recordedStep
                    transcribedStep
                    if enhancedText != nil {
                        enhancedStep
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)

            hairline

            footer
        }
        .task {
            // The language tokenizer can take a moment on long text, so count off the main thread.
            let text = transcription.preferredHistoryText
            words = await Task.detached(priority: .utility) { WordCounter.count(in: text) }.value
        }
    }

    @ViewBuilder
    private var header: some View {
        switch chrome {
        case .sheet(let onNewer, let onOlder, let onClose):
            HistorySheetHeader(
                transcription: transcription,
                onNewer: onNewer,
                onOlder: onOlder,
                onClose: onClose
            )
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 16)
        case .panel(let onBack):
            HStack(spacing: 10) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(AppTheme.Surface.controlActive))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back to history")
                .accessibilityLabel("Back to history")

                HistoryModeBadge(transcription: transcription, size: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text(transcription.modeName.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Transcription"))
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(
                        verbatim: HistoryFormat.dayTitle(for: transcription.timestamp) + " · "
                            + transcription.timestamp.formatted(.dateTime.hour().minute())
                    )
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(1)
                }

                // Lets the floating panel be dragged by its header.
                HistoryWindowDragArea()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if transcription.historyEntryState.isProblem {
                    HistoryStatePill(state: transcription.historyEntryState)
                }

                HistoryInfoButton(transcription: transcription)
            }
            .padding(.horizontal, 16)
            .frame(height: 58)
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(AppTheme.Border.subtle)
            .frame(height: 1)
    }

    // MARK: - Timeline

    private var recordedStep: some View {
        JournalStep(
            tint: AppTheme.Data.audio,
            title: "Recorded",
            detail: transcription.duration > 0 ? HistoryFormat.clock(transcription.duration) : "",
            isLast: false
        ) {
            if let audioURL {
                JournalLink("Show in Finder", systemImage: "folder") {
                    HistoryDetailActions.revealInFinder(audioURL)
                }
            }
        } content: {
            if let audioURL {
                JournalAudioPlayer(url: audioURL)
            } else {
                Text("The audio for this recording wasn't kept.")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Text.muted)
            }
        }
    }

    @ViewBuilder
    private var transcribedStep: some View {
        // The transcript is the final text unless an enhancement succeeded.
        let isFinal = !transcription.hasEnhancedHistoryText
        let detail = [transcription.transcriptionModelName, transcription.transcriptionDuration?.formatTiming()]
            .compactMap { $0 }
            .joined(separator: " · ")

        if transcriptionFailed {
            JournalStep(
                tint: state.tint,
                title: state == .failed ? "Couldn't transcribe" : "Canceled",
                detail: detail,
                isLast: true
            ) {
                EmptyView()
            } content: {
                Text(transcription.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if audioURL != nil {
                    transcribeChip(title: "Try again")
                }
            }
        } else if isFinal {
            JournalStep(
                tint: AppTheme.Data.transcript,
                title: "Transcribed",
                detail: detail,
                isLast: enhancedText == nil,
                isFinal: true
            ) {
                EmptyView()
            } content: {
                finalText(Text(transcription.text))
                HStack(spacing: 6) {
                    transcribeChip(title: "Transcribe again")
                    if enhancedText == nil {
                        enhanceChip(title: "Enhance")
                    }
                }
            }
        } else {
            JournalStep(
                tint: AppTheme.Data.transcript,
                title: "Transcribed",
                detail: detail,
                isLast: false
            ) {
                JournalLink(showsOriginal ? "Hide" : "What you said", systemImage: "text.quote", isActive: showsOriginal) {
                    withAnimation(animation) { showsOriginal.toggle() }
                }
            } content: {
                Text(transcription.text)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(showsOriginal ? nil : 1)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    transcribeChip(title: "Transcribe again")
                    if showsOriginal {
                        JournalPillButton(
                            didCopyOriginal ? "Copied" : "Copy",
                            systemImage: didCopyOriginal ? "checkmark" : "doc.on.doc"
                        ) {
                            _ = ClipboardManager.copyToClipboard(transcription.text)
                            didCopyOriginal = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                didCopyOriginal = false
                            }
                        }
                        .help("Copy what you said, before enhancement")
                        .transition(.opacity)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var enhancedStep: some View {
        if let enhancedText {
            let detail = [
                transcription.promptName,
                transcription.aiEnhancementModelName,
                transcription.enhancementDuration?.formatTiming(),
            ]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")

            if state == .enhancementFailed {
                JournalStep(
                    tint: state.tint,
                    title: "Enhancement failed",
                    detail: detail,
                    isLast: true
                ) {
                    EmptyView()
                } content: {
                    Text(enhancedText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    enhanceChip(title: "Try again")
                }
            } else {
                JournalStep(
                    tint: AppTheme.Data.enhancement,
                    title: "Enhanced",
                    detail: detail,
                    isLast: true,
                    isFinal: true
                ) {
                    JournalLink(
                        showsChanges ? "Hide changes" : "Show changes",
                        systemImage: "plus.forwardslash.minus",
                        isActive: showsChanges
                    ) {
                        if changes == nil {
                            changes = HistoryTextDiff.attributed(from: transcription.text, to: enhancedText)
                        }
                        withAnimation(animation) { showsChanges.toggle() }
                    }
                } content: {
                    if showsChanges, let changes {
                        VStack(alignment: .leading, spacing: 10) {
                            finalText(Text(changes))
                            HStack(spacing: 14) {
                                legend(AppTheme.Status.error, "Removed")
                                legend(AppTheme.Status.positive, "Added")
                            }
                        }
                    } else {
                        finalText(Text(enhancedText))
                    }
                    enhanceChip(title: "Enhance again")
                }
            }
        }
    }

    /// The text that was actually used.
    private func finalText(_ text: Text) -> some View {
        text
            .font(.system(size: 14))
            .lineSpacing(4)
            .foregroundStyle(AppTheme.Text.primary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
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

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if let work = actions.work {
                ProgressView()
                    .controlSize(.small)
                Text(work == .retranscribing ? "Transcribing again…" : "Enhancing…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.Text.secondary)
            } else if let words {
                Text("^[\(words) word](inflect: true)")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.muted)
            }

            Spacer(minLength: 8)

            if let onPaste {
                JournalPillButton(
                    didCopy ? "Copied" : "Copy",
                    systemImage: didCopy ? "checkmark" : "doc.on.doc",
                    action: copy
                )
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .help("Copy the final text (⇧⌘C)")

                primaryButton(title: "Paste", systemImage: "arrow.down.doc", shortcut: "↵", action: onPaste)
                    .help("Paste the final text where you were typing (↵)")
            } else {
                primaryButton(
                    title: didCopy ? "Copied" : "Copy",
                    systemImage: didCopy ? "checkmark" : "doc.on.doc",
                    action: copy
                )
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .help("Copy the final text (⇧⌘C)")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 54)
    }

    private func primaryButton(
        title: LocalizedStringKey,
        systemImage: String,
        shortcut: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
                if let shortcut {
                    Text(verbatim: shortcut)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .opacity(0.7)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.Action.primaryForeground)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(Capsule().fill(AppTheme.Action.primaryFill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func copy() {
        _ = ClipboardManager.copyToClipboard(transcription.preferredHistoryText)
        didCopy = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            didCopy = false
        }
    }

    // MARK: - Step Actions

    /// Picks a mode, then transcribes the recording again with it.
    private func transcribeChip(title: LocalizedStringKey) -> some View {
        JournalChip(
            actions.work == .retranscribing ? "Transcribing…" : title,
            systemImage: "arrow.clockwise",
            isLoading: actions.work == .retranscribing,
            isOpen: isShowingModes
        ) {
            isShowingModes.toggle()
        }
        .disabled(actions.isWorking || audioURL == nil)
        .help(audioURL == nil ? "The audio wasn't kept, so it can't be transcribed again." : "Pick a mode and transcribe again")
        .popover(isPresented: $isShowingModes, arrowEdge: .bottom) {
            ModePopover(selectedModeId: modeManager.currentEffectiveConfiguration?.id) { mode in
                modeManager.setActiveConfiguration(mode)
                isShowingModes = false
                actions.retranscribe(
                    transcription,
                    using: mode,
                    engine: engine,
                    modelContext: modelContext,
                    onUpdated: onTranscriptionUpdated
                )
            }
        }
    }

    /// Picks a prompt, then enhances the transcript with it.
    private func enhanceChip(title: LocalizedStringKey) -> some View {
        JournalChip(
            actions.work == .enhancing ? "Enhancing…" : title,
            systemImage: "wand.and.stars",
            isLoading: actions.work == .enhancing,
            isOpen: isShowingPrompts
        ) {
            isShowingPrompts.toggle()
        }
        .disabled(actions.isWorking)
        .help("Pick a prompt and enhance")
        .popover(isPresented: $isShowingPrompts, arrowEdge: .bottom) {
            JournalPromptPopover(enhancementService: enhancementService) { prompt in
                isShowingPrompts = false
                actions.enhance(
                    transcription,
                    using: prompt,
                    enhancementService: enhancementService,
                    modelContext: modelContext
                )
            }
        }
    }
}

// MARK: - Step

/// One line of the timeline: a dot, a title with its details, an optional link on the
/// right, and optional content below. The final step gets a larger, ringed dot.
private struct JournalStep<Trailing: View, Content: View>: View {
    let tint: Color
    let title: LocalizedStringKey
    let detail: String
    let isLast: Bool
    var isFinal = false
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    private static var nodeColumn: CGFloat { 12 }
    private static var headerHeight: CGFloat { 20 }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            node
                .frame(width: Self.nodeColumn, height: Self.headerHeight)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.primary)

                    if !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(AppTheme.Text.muted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 8)

                    trailing()
                }
                .frame(minHeight: Self.headerHeight)

                content()
            }
            .padding(.bottom, isLast ? 0 : 18)
        }
        .background(alignment: .topLeading) {
            if !isLast {
                Rectangle()
                    .fill(AppTheme.Border.tint)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                    .padding(.top, Self.headerHeight - 2)
                    .padding(.leading, Self.nodeColumn / 2 - 0.5)
            }
        }
    }

    private var node: some View {
        ZStack {
            if isFinal {
                Circle()
                    .fill(tint.opacity(0.22))
                    .frame(width: 12, height: 12)
            }
            Circle()
                .fill(tint)
                .frame(width: isFinal ? 6 : 7, height: isFinal ? 6 : 7)
        }
        .accessibilityHidden(true)
    }
}

/// A small text action on a step's line: an icon and a label, grey until hovered.
/// While it's on (showing what it reveals) it stays dark.
private struct JournalLink: View {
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

// MARK: - Chip

/// A secondary pill under a step: an icon, the action, and a small arrow. The mode or prompt
/// is chosen in the picker it opens, so the button itself stays short.
private struct JournalChip: View {
    let title: LocalizedStringKey
    let systemImage: String
    let isLoading: Bool
    let isOpen: Bool
    let action: () -> Void

    init(
        _ title: LocalizedStringKey,
        systemImage: String,
        isLoading: Bool = false,
        isOpen: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.isOpen = isOpen
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Group {
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: systemImage)
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .frame(width: 13)

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .opacity(0.6)
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .fixedSize()
        }
        .buttonStyle(JournalChipButtonStyle(isOpen: isOpen))
    }
}

/// A plain secondary pill: icon and label, same look as `JournalChip`.
private struct JournalPillButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 13)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .fixedSize()
        }
        .buttonStyle(JournalChipButtonStyle(isOpen: false))
    }
}

// MARK: - Audio

/// The recording's player: a round play button, the waveform (click to jump), the times and
/// a speed pill. Built on the same player engine as the original detail page.
private struct JournalAudioPlayer: View {
    let url: URL
    @StateObject private var player = AudioPlayerManager()

    private var rateLabel: String {
        player.playbackRate == 1.0 ? "1×" : player.playbackRate == 1.5 ? "1.5×" : "2×"
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                player.isPlaying ? player.pause() : player.play()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AppTheme.Action.primaryForeground)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AppTheme.Action.primaryFill))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(player.isPlaying ? "Pause" : "Play")
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            time(player.currentTime)

            WaveformView(
                samples: player.waveformSamples,
                currentTime: player.currentTime,
                duration: player.duration,
                isLoading: player.isLoadingWaveform,
                onSeek: { player.seek(to: $0) }
            )
            .frame(height: 24)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")

            time(player.duration)

            Button {
                player.cyclePlaybackRate()
            } label: {
                Text(verbatim: rateLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .frame(height: 26)
            }
            .buttonStyle(JournalChipButtonStyle(tone: .accent, isOpen: player.playbackRate != 1.0))
            .help("Playback speed")
            .accessibilityLabel("Playback speed")
        }
        .padding(.leading, 5)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(Capsule().fill(AppTheme.Surface.subtle))
        .onAppear { player.loadAudio(from: url) }
        .onDisappear { player.cleanup() }
    }

    private func time(_ value: TimeInterval) -> some View {
        Text(verbatim: String(format: "%d:%02d", Int(value) / 60, Int(value) % 60))
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(AppTheme.Text.secondary)
    }
}

/// The two pill tones on the sheet: accent for the recording's player, and a solid custom
/// grey for the step actions, set per appearance so it always stands off the sheet.
private enum JournalPillTone {
    case accent
    case neutral

    var foreground: Color {
        self == .accent ? AppTheme.Accent.primary : AppTheme.Text.primary
    }

    func fill(isPressed: Bool, isHovered: Bool) -> Color {
        switch self {
        case .accent:
            if isPressed { return AppTheme.Accent.primary.opacity(0.26) }
            if isHovered { return AppTheme.Accent.primary.opacity(0.20) }
            return AppTheme.Accent.primary.opacity(0.14)
        case .neutral:
            if isPressed { return Self.neutralPressed }
            if isHovered { return Self.neutralHover }
            return Self.neutralRest
        }
    }

    // Darker than the sheet in light mode, lighter than it in dark mode.
    private static let neutralRest = grey(light: 0.865, dark: 0.30)
    private static let neutralHover = grey(light: 0.825, dark: 0.34)
    private static let neutralPressed = grey(light: 0.78, dark: 0.385)

    private static func grey(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(white: isDark ? dark : light, alpha: 1)
        })
    }
}

/// Pill surface for the sheet's secondary buttons. No border, no shadow; deeper on hover and
/// while pressed or open; faded when disabled.
private struct JournalChipButtonStyle: ButtonStyle {
    var tone: JournalPillTone = .neutral
    let isOpen: Bool

    func makeBody(configuration: Configuration) -> some View {
        JournalChipButtonBody(
            label: configuration.label,
            tone: tone,
            isPressed: configuration.isPressed,
            isOpen: isOpen
        )
    }
}

private struct JournalChipButtonBody<Label: View>: View {
    let label: Label
    let tone: JournalPillTone
    let isPressed: Bool
    let isOpen: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        label
            .foregroundStyle(tone.foreground)
            .background(Capsule().fill(tone.fill(isPressed: isPressed || isOpen, isHovered: isHovered && isEnabled)))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: isPressed)
    }
}

/// The enhancement prompts, in the same popover the original detail page used.
private struct JournalPromptPopover: View {
    @ObservedObject var enhancementService: AIEnhancementService
    let onSelect: (CustomPrompt) -> Void

    var body: some View {
        let configuration = HistoryDetailActions.enhancementConfiguration(enhancementService: enhancementService)
        let prompts = enhancementService.allPrompts
        let promptsUnavailable = configuration?.provider == .voiceInkRefine

        VStack(alignment: .leading, spacing: 8) {
            Text("Select Prompt")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 8)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if promptsUnavailable {
                        Text("Custom prompts aren't available with VoiceInk Refine. Select another mode first.")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 6)
                    }

                    if prompts.isEmpty {
                        Text("No Prompts Available")
                            .font(.system(size: 13))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    } else {
                        ForEach(prompts) { prompt in
                            EnhancementPromptRow(
                                prompt: prompt,
                                isSelected: configuration?.prompt?.id == prompt.id,
                                isDisabled: promptsUnavailable,
                                action: { onSelect(prompt) }
                            )
                            .disabled(promptsUnavailable)
                        }
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.never)
        }
        .frame(width: 230)
        .frame(maxHeight: 340)
        .padding(.vertical, 8)
        .background(AppTheme.Surface.window)
        .popoverAppAppearance()
    }
}

// MARK: - Word Diff

/// Word-by-word comparison of the original transcript and the enhanced text.
enum HistoryTextDiff {
    /// Above this many word pairs the comparison is skipped to keep the view responsive.
    private static let maximumComparisons = 4_000_000

    static func attributed(from original: String, to revised: String) -> AttributedString {
        let oldWords = original.split(whereSeparator: \.isWhitespace).map(String.init)
        let newWords = revised.split(whereSeparator: \.isWhitespace).map(String.init)

        guard oldWords.count * newWords.count <= maximumComparisons else {
            return AttributedString(revised)
        }

        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in newWords.difference(from: oldWords) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        var result = AttributedString()
        var oldIndex = 0
        var newIndex = 0

        func append(_ word: String, kind: Kind) {
            if !result.characters.isEmpty {
                result += AttributedString(" ")
            }
            var run = AttributedString(word)
            switch kind {
            case .same:
                break
            case .removed:
                run.foregroundColor = AppTheme.Status.error
                run.strikethroughStyle = .single
                run.backgroundColor = AppTheme.Status.error.opacity(0.12)
            case .added:
                run.backgroundColor = AppTheme.Status.positive.opacity(0.20)
            }
            result += run
        }

        while oldIndex < oldWords.count || newIndex < newWords.count {
            if oldIndex < oldWords.count, removed.contains(oldIndex) {
                append(oldWords[oldIndex], kind: .removed)
                oldIndex += 1
            } else if newIndex < newWords.count, inserted.contains(newIndex) {
                append(newWords[newIndex], kind: .added)
                newIndex += 1
            } else if oldIndex < oldWords.count, newIndex < newWords.count {
                append(newWords[newIndex], kind: .same)
                oldIndex += 1
                newIndex += 1
            } else if oldIndex < oldWords.count {
                append(oldWords[oldIndex], kind: .removed)
                oldIndex += 1
            } else {
                append(newWords[newIndex], kind: .added)
                newIndex += 1
            }
        }
        return result
    }

    private enum Kind {
        case same
        case removed
        case added
    }
}

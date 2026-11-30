import SwiftData
import SwiftUI

/// The History detail: a sheet over the cards with a short, quiet timeline.
///
/// Each step is one line (recorded, transcribed, enhanced). When processing changed the model's
/// words, a + on the line reveals a Processed step between them. Only the final text is shown in full; earlier versions and each step's
/// changes against what was first transcribed are one click away. Transcribe again and enhance again
/// sit in the step they redo. The ⓘ button in the header opens the full details and the AI
/// request.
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
    @State private var changes: [HistoryDiffLine]?
    @State private var showsProcessing = false
    @State private var showsProcessedChanges = false
    @State private var processedChanges: [HistoryDiffLine]?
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
    /// Processing changed the model's words, so the + can show the Processed step.
    private var hasProcessing: Bool { !transcriptionFailed && transcription.rawText != nil }
    /// The model's own words while the Processed step is shown; nil while it's hidden, so
    /// Transcribed holds the processed text as the version that was used.
    private var shownRawText: String? { showsProcessing ? transcription.rawText : nil }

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
                    if hasProcessing && !showsProcessing {
                        JournalCollapsedStep(
                            tint: AppTheme.Data.purple,
                            title: "Processed",
                            help: "Show processing",
                            continuesLine: enhancedText != nil,
                            action: toggleProcessing
                        )
                    }
                    processedStep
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
        } else if shownRawText == nil && isFinal {
            JournalStep(
                tint: AppTheme.Data.transcript,
                title: "Transcribed",
                detail: detail,
                isLast: enhancedText == nil && !hasProcessing,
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
            // The model's own words when processing changed them, else the transcript before
            // enhancement. Either way a later step holds the text that was used.
            let heard = shownRawText ?? transcription.text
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
                earlierText(Text(heard), expanded: showsOriginal)
                HStack(spacing: 8) {
                    transcribeChip(title: "Transcribe again")
                    if showsOriginal {
                        JournalPillButton(
                            didCopyOriginal ? "Copied" : "Copy",
                            systemImage: didCopyOriginal ? "checkmark" : "doc.on.doc"
                        ) {
                            _ = ClipboardManager.copyToClipboard(heard)
                            didCopyOriginal = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                didCopyOriginal = false
                            }
                        }
                        .help(
                            shownRawText == nil
                                ? "Copy what you said, before enhancement"
                                : "Copy what you said, before processing"
                        )
                        .transition(.opacity)
                    }
                }
            }
        }
    }

    /// Filtering, vocabulary, formatting and word replacements, when they changed the model's
    /// words. Its changes compare it with what was transcribed.
    @ViewBuilder
    private var processedStep: some View {
        if !transcriptionFailed, let rawText = shownRawText {
            let isFinal = !transcription.hasEnhancedHistoryText
            JournalStep(
                tint: AppTheme.Data.purple,
                title: "Processed",
                detail: "",
                isLast: enhancedText == nil,
                isFinal: isFinal,
                titleAction: JournalTitleAction(help: "Hide processing", perform: toggleProcessing)
            ) {
                JournalLink(
                    showsProcessedChanges ? "Hide changes" : "Show changes",
                    systemImage: "plus.forwardslash.minus",
                    isActive: showsProcessedChanges
                ) {
                    if processedChanges == nil {
                        processedChanges = HistoryTextDiff.lines(from: rawText, to: transcription.text)
                    }
                    withAnimation(animation) { showsProcessedChanges.toggle() }
                }
            } content: {
                if showsProcessedChanges, let processedChanges {
                    changesView(processedChanges, isFinal: isFinal)
                } else if isFinal {
                    finalText(Text(transcription.text))
                } else {
                    earlierText(Text(transcription.text), expanded: false)
                }
                if enhancedText == nil {
                    enhanceChip(title: "Enhance")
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
                            changes = enhancedChanges()
                        }
                        withAnimation(animation) { showsChanges.toggle() }
                    }
                } content: {
                    if showsChanges, let changes {
                        changesView(changes, isFinal: true)
                    } else {
                        finalText(Text(enhancedText))
                    }
                    enhanceChip(title: "Enhance again")
                }
            }
        }
    }

    /// Shows or hides the Processed step. Diffs are measured from the first version shown, so an
    /// open enhanced diff is measured again.
    private func toggleProcessing() {
        withAnimation(animation) {
            showsProcessing.toggle()
            showsProcessedChanges = false
            changes = showsChanges ? enhancedChanges() : nil
        }
    }

    /// The enhanced text marked against the first version shown: the model's own words while
    /// the Processed step is shown, else the transcript.
    private func enhancedChanges() -> [HistoryDiffLine]? {
        guard let enhancedText else { return nil }
        return HistoryTextDiff.lines(from: shownRawText ?? transcription.text, to: enhancedText)
    }

    /// A version before the final one: quieter, one line unless expanded.
    private func earlierText(_ text: Text, expanded: Bool) -> some View {
        text
            .font(.system(size: 13))
            .lineSpacing(3)
            .foregroundStyle(AppTheme.Text.secondary)
            .lineLimit(expanded ? nil : 1)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A step's text marked against what was first transcribed, line by line, with the legend.
    @ViewBuilder
    private func changesView(_ changes: [HistoryDiffLine], isFinal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(changes) { line in
                    diffRow(line, isFinal: isFinal)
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

    /// One line of a diff: unchanged and edited lines read as text, removed and added lines sit
    /// on a tinted row with a − or + in the gutter.
    private func diffRow(_ line: HistoryDiffLine, isFinal: Bool) -> some View {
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
            RoundedRectangle(cornerRadius: 5, style: .continuous)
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

/// A title that does something when clicked, with a chevron after it: the Processed step's
/// title hides the step again.
private struct JournalTitleAction {
    let help: LocalizedStringKey
    let perform: () -> Void
}

/// A step left out of the timeline until asked for: a hollow dot on the line and the step's
/// muted title with a chevron, where the step would be. Clicking it shows the step.
private struct JournalCollapsedStep: View {
    let tint: Color
    let title: LocalizedStringKey
    let help: LocalizedStringKey
    /// A step follows, so the line runs on below.
    let continuesLine: Bool
    let action: () -> Void

    @State private var isHovered = false

    private static var nodeColumn: CGFloat { 12 }
    private static var headerHeight: CGFloat { 20 }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 14) {
                    Circle()
                        .strokeBorder(tint.opacity(isHovered ? 0.9 : 0.55), lineWidth: 1.5)
                        .frame(width: 8, height: 8)
                        .frame(width: Self.nodeColumn, height: Self.headerHeight)

                    HStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(isHovered ? AppTheme.Text.secondary : AppTheme.Text.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(help)
            .accessibilityHint(help)

            Spacer(minLength: 0)
        }
        .padding(.bottom, continuesLine ? 18 : 0)
        .background(alignment: .topLeading) {
            if continuesLine {
                Rectangle()
                    .fill(AppTheme.Border.tint)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                    .padding(.top, Self.headerHeight - 2)
                    .padding(.leading, Self.nodeColumn / 2 - 0.5)
            }
        }
    }
}

/// One line of the timeline: a dot, a title with its details, an optional link on the
/// right, and optional content below. The final step gets a larger, ringed dot.
private struct JournalStep<Trailing: View, Content: View>: View {
    let tint: Color
    let title: LocalizedStringKey
    let detail: String
    let isLast: Bool
    var isFinal = false
    var titleAction: JournalTitleAction? = nil
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    @State private var isTitleHovered = false

    private static var nodeColumn: CGFloat { 12 }
    private static var headerHeight: CGFloat { 20 }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            node
                .frame(width: Self.nodeColumn, height: Self.headerHeight)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    titleView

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

    @ViewBuilder
    private var titleView: some View {
        if let titleAction {
            Button(action: titleAction.perform) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(isTitleHovered ? AppTheme.Text.secondary : AppTheme.Text.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isTitleHovered = $0 }
            .help(titleAction.help)
            .accessibilityHint(titleAction.help)
        } else {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.primary)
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

// MARK: - Diff

/// One row of a step's changes.
struct HistoryDiffLine: Identifiable {
    enum Kind {
        case same
        /// An edited line: its removed and added words are marked inside it.
        case changed
        case removed
        case added
    }

    let id: Int
    let kind: Kind
    let text: AttributedString
}

/// Compares two versions of a transcript the way a code review does, simplified for prose.
///
/// Lines first, so unchanged lines stay plain and line breaks stay where they are. Each run of
/// changed lines is then compared word by word, with line breaks as words of their own, so a
/// paragraph that became an email keeps its words marked line by line and its new breaks show
/// as added rows. When too little of a run survives, as with a translation or an assistant's
/// answer to a question, it is shown as removed rows and then added rows, the way Git and
/// GitHub show a rewrite.
enum HistoryTextDiff {
    /// A run of changed lines is compared word by word while at least this share of its words
    /// survives. Very short runs always are.
    private static let editedSimilarity = 0.4
    private static let alwaysEditedWordCount = 3
    /// Past these sizes the comparison gives up and shows rows whole, to stay responsive.
    private static let maximumLineComparisons = 1_000_000
    private static let maximumWordComparisons = 250_000

    /// Stands for a line break among words. Words never contain one, as they come from lines.
    private static let lineBreak = "\n"
    /// How a removed line break shows inside the line it joined.
    private static let removedBreakMark = "¶"

    private struct Row {
        let kind: HistoryDiffLine.Kind
        let text: AttributedString

        init(_ kind: HistoryDiffLine.Kind, _ text: AttributedString) {
            self.kind = kind
            self.text = text
        }
    }

    static func lines(from original: String, to revised: String) -> [HistoryDiffLine] {
        let oldLines = lines(in: original)
        let newLines = lines(in: revised)
        guard oldLines.count * newLines.count <= maximumLineComparisons else {
            return numbered(newLines.map { Row(.same, AttributedString($0)) })
        }

        var rows: [Row] = []
        var removed: [String] = []
        var added: [String] = []
        func flushHunk() {
            rows += hunk(removed: removed, added: added)
            removed = []
            added = []
        }

        for operation in operations(from: oldLines, to: newLines) {
            switch operation {
            case .same(let line):
                flushHunk()
                rows.append(Row(.same, AttributedString(line)))
            case .removed(let line):
                removed.append(line)
            case .added(let line):
                added.append(line)
            }
        }
        flushHunk()
        return numbered(rows)
    }

    // MARK: Hunks

    /// One run of removed and added lines.
    private static func hunk(removed: [String], added: [String]) -> [Row] {
        guard !removed.isEmpty || !added.isEmpty else { return [] }
        let wholeRows = removed.map { Row(.removed, AttributedString($0)) }
            + added.map { Row(.added, AttributedString($0)) }
        guard !removed.isEmpty, !added.isEmpty else { return wholeRows }

        let oldTokens = tokens(in: removed)
        let newTokens = tokens(in: added)
        guard oldTokens.count * newTokens.count <= maximumWordComparisons else { return wholeRows }

        let edits = operations(from: oldTokens, to: newTokens)
        let oldWordCount = oldTokens.filter { $0 != lineBreak }.count
        let newWordCount = newTokens.filter { $0 != lineBreak }.count
        let longest = max(oldWordCount, newWordCount)
        if longest > alwaysEditedWordCount {
            let kept = edits.filter { $0.isSame && $0.value != lineBreak }.count
            guard Double(kept) / Double(longest) >= editedSimilarity else { return wholeRows }
        }
        return editedRows(readable(edits))
    }

    /// Splits word changes back into rows at the line breaks the new text has. A removed break
    /// stays inside the line it joined, as a struck mark.
    private static func editedRows(_ edits: [Operation<String>]) -> [Row] {
        var rows: [Row] = []
        var current: [Operation<String>] = []

        func endRow(breakKind: OperationKind?) {
            let kinds = Set(current.map(\.kind))
            let kind: HistoryDiffLine.Kind
            if current.isEmpty {
                kind = breakKind == .added ? .added : .same
            } else if kinds == [.added] {
                kind = .added
            } else if kinds == [.removed] {
                kind = .removed
            } else if kinds == [.same] {
                kind = .same
            } else {
                kind = .changed
            }
            rows.append(Row(kind, rendered(current, marked: kind == .changed)))
            current = []
        }

        for edit in edits {
            if edit.value == lineBreak {
                if edit.kind == .removed {
                    current.append(.removed(removedBreakMark))
                } else {
                    endRow(breakKind: edit.kind)
                }
            } else {
                current.append(edit)
            }
        }
        if !current.isEmpty {
            endRow(breakKind: nil)
        }
        return rows
    }

    private static func lines(in text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0) }
    }

    /// The words of `lines`, with a line break between each line.
    private static func tokens(in lines: [String]) -> [String] {
        var tokens: [String] = []
        for (index, line) in lines.enumerated() {
            if index > 0 { tokens.append(lineBreak) }
            tokens += line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        }
        return tokens
    }

    private static func numbered(_ rows: [Row]) -> [HistoryDiffLine] {
        rows.enumerated().map { HistoryDiffLine(id: $0.offset, kind: $0.element.kind, text: $0.element.text) }
    }

    // MARK: Words

    /// Fewer, larger changes, as diff-match-patch's semantic cleanup does: a single word kept
    /// between two changes joins them when it is no longer than the changes on either side,
    /// and each change lists what was removed before what was added.
    private static func readable(_ edits: [Operation<String>]) -> [Operation<String>] {
        var runs: [[Operation<String>]] = []
        for edit in edits {
            if let last = runs.last, last[0].isSame == edit.isSame {
                runs[runs.count - 1].append(edit)
            } else {
                runs.append([edit])
            }
        }

        var merged = runs
        for index in runs.indices where index > 0 && index < runs.count - 1 {
            guard runs[index].count == 1, case .same(let word) = runs[index][0], word != lineBreak else { continue }
            if word.count <= changeSize(runs[index - 1]) && word.count <= changeSize(runs[index + 1]) {
                merged[index] = [.removed(word), .added(word)]
            }
        }

        var result: [Operation<String>] = []
        var removed: [String] = []
        var added: [String] = []
        func flush() {
            result += removed.map { Operation<String>.removed($0) }
            result += added.map { Operation<String>.added($0) }
            removed = []
            added = []
        }
        for edit in merged.joined() {
            switch edit {
            case .same:
                flush()
                result.append(edit)
            case .removed(let word):
                removed.append(word)
            case .added(let word):
                added.append(word)
            }
        }
        flush()
        return result
    }

    /// The larger of what a run of changes removed and added, in characters.
    private static func changeSize(_ run: [Operation<String>]) -> Int {
        let removed = run.filter { $0.kind == .removed }.reduce(0) { $0 + $1.value.count }
        let added = run.filter { $0.kind == .added }.reduce(0) { $0 + $1.value.count }
        return max(removed, added)
    }

    /// The words of a row joined by spaces; with `marked`, removed and added words are styled.
    private static func rendered(_ edits: [Operation<String>], marked: Bool) -> AttributedString {
        var result = AttributedString()
        var previous: Operation<String>?
        for edit in edits {
            if let previous {
                var space = AttributedString(" ")
                // A space inside a run of changes is marked too, so the run reads as one block.
                if marked && previous.kind == edit.kind { style(&space, edit.kind) }
                result += space
            }
            var word = AttributedString(edit.value)
            if marked { style(&word, edit.kind) }
            result += word
            previous = edit
        }
        return result
    }

    private static func style(_ run: inout AttributedString, _ kind: OperationKind) {
        switch kind {
        case .same:
            break
        case .removed:
            run.foregroundColor = AppTheme.Status.error
            run.strikethroughStyle = .single
            run.backgroundColor = AppTheme.Status.error.opacity(0.14)
        case .added:
            run.backgroundColor = AppTheme.Status.positive.opacity(0.22)
        }
    }

    // MARK: Operations

    private enum OperationKind: Hashable {
        case same
        case removed
        case added
    }

    private enum Operation<Element: Hashable> {
        case same(Element)
        case removed(Element)
        case added(Element)

        var isSame: Bool { kind == .same }

        var kind: OperationKind {
            switch self {
            case .same: .same
            case .removed: .removed
            case .added: .added
            }
        }

        var value: Element {
            switch self {
            case .same(let value), .removed(let value), .added(let value): value
            }
        }
    }

    /// The edit script from `old` to `new`, in reading order.
    private static func operations<Element: Hashable>(from old: [Element], to new: [Element]) -> [Operation<Element>] {
        var removedOffsets = Set<Int>()
        var insertedOffsets = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removedOffsets.insert(offset)
            case .insert(let offset, _, _): insertedOffsets.insert(offset)
            }
        }

        var result: [Operation<Element>] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < old.count || newIndex < new.count {
            if oldIndex < old.count, removedOffsets.contains(oldIndex) {
                result.append(.removed(old[oldIndex]))
                oldIndex += 1
            } else if newIndex < new.count, insertedOffsets.contains(newIndex) {
                result.append(.added(new[newIndex]))
                newIndex += 1
            } else if oldIndex < old.count, newIndex < new.count {
                result.append(.same(new[newIndex]))
                oldIndex += 1
                newIndex += 1
            } else if oldIndex < old.count {
                result.append(.removed(old[oldIndex]))
                oldIndex += 1
            } else {
                result.append(.added(new[newIndex]))
                newIndex += 1
            }
        }
        return result
    }
}

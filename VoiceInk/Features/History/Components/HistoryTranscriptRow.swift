import SwiftUI

// MARK: - Colours

/// The app's own colours, so History, Quick History and the Dashboard match every other page:
/// the standard card, separator, hover and selection tints, all of which follow light and dark mode.
enum HistoryInboxColors {
    static let separator = AppTheme.Border.subtle
    static let hover = AppTheme.Insights.hover
    static let selection = AppTheme.Selection.fill
    static let checkboxFill = AppTheme.Surface.control
    static let copyFill = AppTheme.Surface.controlActive
    static let copyFillHover = AppTheme.Selection.fill
}

// MARK: - Day Heading

/// "Today" on the left, the count and total length on the right, in small grey type.
struct HistoryDayHeading: View {
    let section: HistoryDaySection

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(section.title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(AppTheme.Text.primary)
            Spacer(minLength: 8)
            Text(summary)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.muted)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var summary: AttributedString {
        var text = AttributedString(localized: "^[\(section.items.count) recording](inflect: true)")
        let duration = section.totalDuration
        if duration >= 1 {
            text += AttributedString(" · " + HistoryFormat.totalDuration(duration))
        }
        return text
    }
}

// MARK: - Day Group

/// The card that holds one day's rows: the same card the Dashboard and Modes pages use. Lazy, so
/// a long day only builds the rows on screen.
struct HistoryDayGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVStack(spacing: 0) {
            content()
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(AppCardBackground(cornerRadius: 14))
    }
}

// MARK: - Row

/// One recording, as shown in History, Quick History and the Dashboard: the mode icon in the
/// same circle the Modes page uses, what was said in bold with the enhanced text under it in
/// grey (only when it was enhanced), and the time with the length under it. Hovering slides
/// the time aside for a round copy button.
///
/// Each place turns on what it needs: multi-select (`onToggleCheck`, the icon becomes a
/// checkbox), a keyboard highlight (`isHighlighted`), double-click to paste (`onPaste`) and
/// Delete in the right-click menu (`onDelete`).
struct HistoryTranscriptRow: View {
    let transcription: Transcription
    var showsSeparator = false
    var isSelected = false
    var isSelecting = false
    var isHighlighted = false
    var onToggleCheck: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onPaste: (() -> Void)? = nil
    /// A single click. History and the Dashboard open the recording; Quick History highlights it.
    let onTap: () -> Void
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var isPillHovered = false
    @State private var didCopy = false

    private var state: HistoryEntryState { transcription.historyEntryState }
    private var failed: Bool { state == .failed || state == .canceled }

    private var lines: (title: String, preview: String) {
        if failed {
            let title = state == .failed ? String(localized: "Couldn’t transcribe") : String(localized: "Canceled")
            let preview = transcription.availableHistoryAudioURL != nil
                ? String(localized: "The audio was kept, so you can try again.")
                : ""
            return (title, preview)
        }
        let rowLines = transcription.historyRowLines
        return (rowLines.original, rowLines.enhanced)
    }

    var body: some View {
        let lines = self.lines

        HStack(alignment: .top, spacing: 12) {
            icon

            VStack(alignment: .leading, spacing: 3) {
                Text(lines.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(failed ? state.tint : AppTheme.Text.primary)
                    .lineLimit(1)
                if !lines.preview.isEmpty {
                    Text(lines.preview)
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            let showsCopy = isHovered || didCopy

            VStack(alignment: .trailing, spacing: 4) {
                Text(transcription.timestamp, format: .dateTime.hour().minute())
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.secondary)

                Text(transcription.duration > 0 ? HistoryFormat.clock(transcription.duration) : " ")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.muted)
                    .frame(height: 22)
            }
            .frame(minWidth: 40, alignment: .trailing)
            .opacity(showsCopy ? 0 : 1)
            .offset(x: showsCopy ? -4 : 0)
            // The pill floats over the time without changing the row's layout.
            .overlay(alignment: .trailing) {
                copyPill
                    .opacity(showsCopy ? 1 : 0)
                    .scaleEffect(showsCopy ? 1 : 0.96, anchor: .trailing)
                    .offset(x: showsCopy ? 0 : 6)
                    .allowsHitTesting(showsCopy)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(rowFill)
        .overlay(alignment: .top) {
            if showsSeparator && !isHovered && !isSelected && !isHighlighted {
                Rectangle()
                    .fill(HistoryInboxColors.separator)
                    .frame(height: 1)
                    .padding(.leading, 58)
                    .padding(.trailing, 14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .simultaneousGesture(
            TapGesture(count: 2).onEnded { onPaste?() },
            including: onPaste == nil ? .none : .all
        )
        .contextMenu {
            Button("Open Details", action: onOpen)
            if let onPaste {
                Button("Paste", action: onPaste)
            }
            Button("Copy", action: copy)
            if let onToggleCheck {
                Button(isSelected ? "Deselect" : "Select", action: onToggleCheck)
            }
            if let audioURL = transcription.availableHistoryAudioURL {
                Button("Show in Finder") {
                    HistoryDetailActions.revealInFinder(audioURL)
                }
            }
            if let onDelete {
                Divider()
                Button("Delete…", role: .destructive, action: onDelete)
            }
        }
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                isHovered = hovering
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(lines.title)
        .accessibilityAddTraits(isSelected || isHighlighted ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, onTap)
        .accessibilityAction(named: "Open details", onOpen)
        .accessibilityAction(named: isSelected ? "Deselect" : "Select") { onToggleCheck?() }
    }

    private var rowFill: Color {
        if isSelected || isHighlighted { return HistoryInboxColors.selection }
        return isHovered ? HistoryInboxColors.hover : .clear
    }

    /// The mode's icon, drawn like everywhere else in the app (a card circle that follows light
    /// and dark mode, the icon in the primary colour); a red "!" for failed recordings; a
    /// checkbox when selecting. It's a select button only where multi-select is on.
    @ViewBuilder
    private var icon: some View {
        if let onToggleCheck {
            Button(action: onToggleCheck) {
                iconContent
            }
            .buttonStyle(.plain)
            .help(isSelected ? "Deselect" : "Select")
            .accessibilityLabel(isSelected ? "Deselect" : "Select")
        } else {
            iconContent
                .accessibilityHidden(true)
        }
    }

    private var iconContent: some View {
        ZStack {
            // The checkbox is smaller than the icon spot, centred in it, so rows don't shift.
            if isSelected {
                Circle()
                    .fill(AppTheme.Accent.primary)
                    .frame(width: 20, height: 20)
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(AppTheme.Text.onAccent)
            } else if isSelecting {
                Circle()
                    .fill(HistoryInboxColors.checkboxFill)
                    .frame(width: 20, height: 20)
                Circle()
                    .strokeBorder(AppTheme.Border.control, lineWidth: 1.5)
                    .frame(width: 20, height: 20)
            } else if failed {
                Circle()
                    .fill(state.tint.opacity(0.14))
                Image(systemName: "exclamationmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(state.tint)
            } else {
                AppCardBackground(isSelected: false, cornerRadius: 16)
                modeGlyph
            }
        }
        .frame(width: 32, height: 32)
        .contentShape(Circle())
    }

    @ViewBuilder
    private var modeGlyph: some View {
        if let icon = transcription.recordedHistoryModeIcon {
            ModeIconView(icon: icon, size: icon.kind == .emoji ? 17 : 13)
        } else {
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
        }
    }

    /// A round copy button with just the icon. On click the icon turns into a tick and the button
    /// fills with the primary colour for a moment.
    private var copyPill: some View {
        Button(action: copy) {
            ZStack {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 9.5, weight: .semibold))
                    .scaleEffect(didCopy ? 0.5 : 1)
                    .opacity(didCopy ? 0 : 1)
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .scaleEffect(didCopy ? 1 : 0.5)
                    .opacity(didCopy ? 1 : 0)
            }
            .foregroundStyle(didCopy ? AppTheme.Surface.window : AppTheme.Text.primary)
            .frame(width: 22, height: 22)
            .background {
                Circle()
                    .fill(didCopy ? AppTheme.Text.primary : (isPillHovered ? HistoryInboxColors.copyFillHover : HistoryInboxColors.copyFill))
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                isPillHovered = hovering
            }
        }
        .help("Copy transcription")
        .accessibilityLabel(didCopy ? "Copied" : "Copy transcription")
    }

    private func copy() {
        _ = ClipboardManager.copyToClipboard(transcription.preferredHistoryText)
        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82)) {
            didCopy = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                didCopy = false
            }
        }
    }
}

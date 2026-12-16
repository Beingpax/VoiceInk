import SwiftUI

// MARK: - Colours

enum HistoryInboxColors {
    static let separator = AppTheme.Border.subtle
    static let hover = AppTheme.Surface.subtle
    static let selection = AppTheme.Surface.card
    static let checkboxFill = AppTheme.Surface.control
}

// MARK: - Day Heading

struct HistoryDayHeading: View {
    let section: HistoryDaySection

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(section.title)
                .font(.headline)
                .foregroundStyle(AppTheme.Text.primary)
            Spacer(minLength: 8)
            Text(summary)
                .font(.subheadline)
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

/// A short run of rows in one card. Scrolling lists use `historyCardSlice` on each row instead.
struct HistoryDayGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .appGroupedCard()
    }
}

/// One row's part of a day's card, so each row can be its own item in a lazy list.
private struct HistoryCardSlice: ViewModifier {
    let isFirst: Bool
    let isLast: Bool

    private let radius = AppTheme.Radius.xlarge

    func body(content: Content) -> some View {
        content
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: isFirst ? radius : 0,
                    bottomLeadingRadius: isLast ? radius : 0,
                    bottomTrailingRadius: isLast ? radius : 0,
                    topTrailingRadius: isFirst ? radius : 0,
                    style: .continuous
                )
            )
            .background {
                // The whole card runs past the row's open edges and is cut to the row, so slices meet without seams.
                AppGroupedCardBackground(cornerRadius: radius)
                    .padding(.top, isFirst ? 0 : -radius * 2)
                    .padding(.bottom, isLast ? 0 : -radius * 2)
                    .mask {
                        Rectangle()
                            .padding(.horizontal, -6)
                            .padding(.top, isFirst ? -6 : 0)
                            .padding(.bottom, isLast ? -6 : 0)
                    }
            }
    }
}

extension View {
    func historyCardSlice(isFirst: Bool, isLast: Bool) -> some View {
        modifier(HistoryCardSlice(isFirst: isFirst, isLast: isLast))
    }
}

// MARK: - Row

/// One recording row for History, Quick History and the Dashboard; optional callbacks add actions.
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
                    .font(.body.weight(.semibold))
                    .foregroundStyle(failed ? state.tint : AppTheme.Text.primary)
                    .lineLimit(1)
                if !lines.preview.isEmpty {
                    Text(lines.preview)
                        .font(.callout)
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            let showsCopy = isHovered || didCopy

            VStack(alignment: .trailing, spacing: 4) {
                Text(transcription.timestamp, format: .dateTime.hour().minute())
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.secondary)

                Text(transcription.duration > 0 ? HistoryFormat.clock(transcription.duration) : " ")
                    .font(.subheadline)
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
                    .font(.caption.weight(.bold))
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
                    .font(.body.weight(.heavy))
                    .foregroundStyle(state.tint)
            } else {
                AppCardBackground(isSelected: false, cornerRadius: AppTheme.Radius.large)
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
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
        }
    }

    private var copyPill: some View {
        Button(action: copy) {
            ZStack {
                Image(systemName: "doc.on.doc")
                    .font(.caption.weight(.semibold))
                    .scaleEffect(didCopy ? 0.5 : 1)
                    .opacity(didCopy ? 0 : 1)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .scaleEffect(didCopy ? 1 : 0.5)
                    .opacity(didCopy ? 1 : 0)
            }
            .foregroundStyle(didCopy ? AppTheme.Status.positive : AppTheme.Text.secondary)
            .frame(width: 24, height: 24)
            .modifier(GlassCircleBackground(isActive: false))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Copy transcription")
        .accessibilityLabel(didCopy ? "Copied" : "Copy transcription")
    }

    private func copy() {
        _ = ClipboardManager.copyToClipboard(transcription.preferredHistoryText)
        CopyFeedback.flash(
            $didCopy,
            showing: reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82),
            hiding: reduceMotion ? nil : .easeInOut(duration: 0.25)
        )
    }
}

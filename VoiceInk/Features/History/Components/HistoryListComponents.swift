import SwiftUI

// MARK: - Day Grouping

struct HistoryDaySection: Identifiable {
    let day: Date
    let items: [Transcription]

    var id: Date { day }

    var totalDuration: TimeInterval {
        items.reduce(0) { $0 + max($1.duration, 0) }
    }

    /// Groups transcriptions that are already sorted newest first into one section per day.
    static func sections(for transcriptions: [Transcription], calendar: Calendar = .current) -> [HistoryDaySection] {
        var sections: [HistoryDaySection] = []
        var currentDay: Date?
        var currentItems: [Transcription] = []

        for transcription in transcriptions {
            let day = calendar.startOfDay(for: transcription.timestamp)
            if day != currentDay {
                if let currentDay, !currentItems.isEmpty {
                    sections.append(HistoryDaySection(day: currentDay, items: currentItems))
                }
                currentDay = day
                currentItems = []
            }
            currentItems.append(transcription)
        }

        if let currentDay, !currentItems.isEmpty {
            sections.append(HistoryDaySection(day: currentDay, items: currentItems))
        }
        return sections
    }

    var title: String { HistoryFormat.dayTitle(for: day) }
}

// MARK: - Entry State

enum HistoryEntryState {
    case plain
    case enhanced
    case enhancementFailed
    case failed
    case canceled

    /// Something went wrong and is worth flagging; plain and enhanced are the normal outcomes.
    var isProblem: Bool {
        self == .failed || self == .canceled || self == .enhancementFailed
    }

    var tint: Color {
        switch self {
        case .plain: AppTheme.Text.muted
        case .enhanced: AppTheme.Data.enhancement
        case .enhancementFailed: AppTheme.Status.warningStrong
        case .failed: AppTheme.Status.error
        case .canceled: AppTheme.Text.muted
        }
    }

    var label: LocalizedStringKey? {
        switch self {
        case .plain: nil
        case .enhanced: "Enhanced"
        case .enhancementFailed: "Enhancement failed"
        case .failed: "Failed"
        case .canceled: "Canceled"
        }
    }

    var systemImage: String? {
        switch self {
        case .plain: nil
        case .enhanced: "sparkles"
        case .enhancementFailed: "exclamationmark.triangle"
        case .failed: "xmark.octagon"
        case .canceled: "slash.circle"
        }
    }
}

extension Transcription {
    var historyEntryState: HistoryEntryState {
        let status = transcriptionStatus.flatMap(TranscriptionStatus.init(rawValue:))
        if status == .failed { return .failed }
        if status == .canceled { return .canceled }
        if hasEnhancedHistoryText { return .enhanced }
        if historyEnhancementDetailText != nil { return .enhancementFailed }
        return .plain
    }

    /// The first sentence as a title and the rest as a preview, for the History list.
    /// Without an early sentence end, the whole text is the title and the list truncates it.
    var historyTitleAndPreview: (title: String, preview: String) {
        let text = historyPreviewText
        let characters = Array(text)

        if characters.count > 14 {
            for index in 12..<min(characters.count - 1, 90)
            where ".?!:".contains(characters[index]) && characters[index + 1] == " " {
                let title = String(characters[...index])
                let rest = String(characters[(index + 2)...]).trimmingCharacters(in: .whitespaces)
                return (title, rest)
            }
        }

        return (text, "")
    }

    /// A single-paragraph preview for the list. Only the start of the text is
    /// processed so very long transcriptions stay cheap to render.
    var historyPreviewText: String {
        String(preferredHistoryText.prefix(700))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

enum HistoryFormat {
    static func dayTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    static func clock(_ duration: TimeInterval) -> String {
        let seconds = max(Int(duration.rounded()), 0)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func totalDuration(_ duration: TimeInterval) -> String {
        Duration.seconds(duration.rounded()).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)
        )
    }
}

// MARK: - Small Building Blocks

/// The recorded mode's icon in the same card circle the Modes page uses, or a microphone when
/// no mode was recorded. Follows light and dark mode.
struct HistoryModeBadge: View {
    let transcription: Transcription
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            AppCardBackground(isSelected: false, cornerRadius: size / 2)
            if let icon = transcription.recordedHistoryModeIcon {
                ModeIconView(icon: icon, size: size * (icon.kind == .emoji ? 0.52 : 0.42))
            } else {
                Image(systemName: "mic.fill")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A quiet grey capsule with a coloured dot, naming a problem (failed, canceled, enhancement failed).
struct HistoryStatePill: View {
    let state: HistoryEntryState

    var body: some View {
        if let label = state.label {
            HStack(spacing: 6) {
                Circle()
                    .fill(state.tint)
                    .frame(width: 6, height: 6)
                Text(label)
                    .lineLimit(1)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(AppTheme.Text.secondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(AppTheme.Surface.controlActive))
        }
    }
}

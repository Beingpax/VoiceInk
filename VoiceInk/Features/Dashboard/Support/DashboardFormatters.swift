import Foundation

enum Formatters {
    static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    static func formattedNumber(_ value: Int) -> String {
        numberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Short counts in the user's language: "7.4K" in English, "1.7万" in Japanese.
    static func formattedCompactNumber(_ value: Int) -> String {
        value.formatted(
            .number
                .notation(.compactName)
                .precision(.fractionLength(0...1))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
    }

    static func localizedHourFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("j")
        return formatter
    }

    static func formattedCompactHoursAndMinutes(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int((interval / 60).rounded()))
        let hours = totalMinutes / 60

        if hours >= 1000 {
            return "\(formattedCompactNumber(hours)) h"
        }

        // "2h 7m" in English, "2時間7分" in Japanese.
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute]
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(totalMinutes * 60)) ?? "\(totalMinutes)m"
    }

    static func formattedSavedTime(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int((interval / 60).rounded()))
        let hours = totalMinutes / 60

        guard hours >= 1000 else {
            return formattedCompactHoursAndMinutes(interval)
        }

        return "\(formattedCompactNumber(hours)) \(String(localized: "hours"))"
    }

    static func formattedDuration(
        _ interval: TimeInterval, style: DateComponentsFormatter.UnitsStyle, fallback: String = "-"
    ) -> String {
        guard interval > 0 else { return fallback }
        let formatter = DateComponentsFormatter()
        formatter.maximumUnitCount = 2
        formatter.unitsStyle = style
        formatter.allowedUnits = interval >= 3600 ? [.hour, .minute] : [.minute, .second]
        return formatter.string(from: interval) ?? fallback
    }

    static func formattedPreciseDuration(_ interval: TimeInterval, fallback: String = "-") -> String {
        guard interval > 0 else {
            return fallback
        }

        let roundedTenths = Int((interval * 10).rounded())

        if roundedTenths < 600 {
            return String(format: "%.1f sec", Double(roundedTenths) / 10)
        }

        if roundedTenths < 36_000 {
            let minutes = roundedTenths / 600
            let seconds = Double(roundedTenths % 600) / 10
            return "\(minutes)m \(String(format: "%.1f", seconds))s"
        }

        let totalMinutes = roundedTenths / 600
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return "\(hours)h \(minutes)m"
    }
}

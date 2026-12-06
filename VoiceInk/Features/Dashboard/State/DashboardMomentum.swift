import Foundation

/// The line under the Dashboard greeting: something true about today or this week, varied from day to day.
enum DashboardMomentum {
    /// Smaller week-to-week changes don't get a line of their own.
    private static let notableChange = 0.1

    static func line(home: DashboardHomeModel, details: DashboardHomeDetails, now: Date = Date()) -> String {
        guard home.hasData else {
            return String(localized: "Record your first session to start building momentum.")
        }

        guard home.weekSessions > 0 else {
            return String(localized: "Welcome back. One dictation gets the momentum going again.")
        }

        let dictatedToday = home.todayWords > 0

        // A record always wins; it's the most notable thing that can happen.
        if dictatedToday, let typical = details.typicalDay, home.todayWords > typical.best {
            return String(localized: "Today is your biggest day in the last 30 days. Keep it going.")
        }

        var lines: [String] = []

        if dictatedToday, home.streakDays >= 3 {
            lines.append(String(
                localized: "Day \(Formatters.formattedNumber(home.streakDays)) of your streak. Keep it alive.",
                comment: "Dashboard line under the greeting. The argument is the streak length in days, at least 3."
            ))
        }
        if !dictatedToday, home.streakDays >= 2 {
            lines.append(String(localized: "Dictate today to keep your streak going."))
        }
        if !dictatedToday {
            lines.append(String(localized: "Nothing dictated yet today. Your first one sets the pace."))
        }
        if dictatedToday, let typical = details.typicalDay, home.todayWords > typical.typical {
            lines.append(String(localized: "You’re already past your typical day. Nice work."))
        }
        if let change = home.change, change >= notableChange {
            lines.append(String(localized: "You’re dictating more than last week. Keep the momentum going."))
        }
        if let change = home.change, change <= -notableChange {
            lines.append(String(localized: "A quieter week than the last. A few dictations will pick it back up."))
        }
        lines.append(home.weekSessions >= 5
            ? String(localized: "You’re on a roll this week. Keep the momentum going.")
            : String(localized: "You’re building momentum this week. Keep it going."))

        // Picked by date, so it doesn't change on every refresh.
        let day = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0
        return lines[day % lines.count]
    }
}

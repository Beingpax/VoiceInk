import Foundation

struct YearInReviewData: Sendable, Equatable {
    struct Item: Sendable, Equatable {
        let name: String
        let count: Int
    }

    struct TopApp: Sendable, Equatable {
        let bundleID: String
        let name: String
        /// 0 to 1, among words whose app is known.
        let share: Double
        let since: Date
    }

    struct Stage: Sendable, Equatable {
        let model: String
        let averageSeconds: Double
    }

    let year: Int
    /// First day of the first active month.
    let firstDay: Date
    let calendar: Calendar
    let dailyWords: [Int]
    let hourlyWords: [Int]
    let talkTime: TimeInterval
    /// First dictation ever, if before this year.
    var usingSince: Date?
    /// 0 to 1, or nil when unknown.
    var onDeviceShare: Double?
    /// Counted in dictations, not words.
    var modes: [Item] = []
    var topApp: TopApp?
    var topWords: [Item] = []
    var transcription: Stage?
    var enhancement: Stage?

    var totalWords: Int { dailyWords.reduce(0, +) }

    var firstActiveDay: Int { dailyWords.firstIndex { $0 > 0 } ?? 0 }

    var bestDay: Int {
        dailyWords.indices.max { dailyWords[$0] < dailyWords[$1] } ?? 0
    }

    var longestStreak: Range<Int> {
        var best = 0..<0
        var start: Int?
        for index in dailyWords.indices {
            if dailyWords[index] > 0 {
                let runStart = start ?? index
                start = runStart
                if index + 1 - runStart > best.count {
                    best = runStart..<(index + 1)
                }
            } else {
                start = nil
            }
        }
        return best
    }

    var pages: Int { totalWords / 500 }

    var typingTime: TimeInterval { DashboardTimeSaving.estimatedTypingTime(words: totalWords) }
    var savedTime: TimeInterval { DashboardTimeSaving.timeSaved(words: totalWords, duration: talkTime) }

    /// Busiest hour, such as “7 PM”.
    var peakHour: String {
        hourText(hourlyWords.indices.max { hourlyWords[$0] < hourlyWords[$1] } ?? 9)
    }

    /// Busiest three hours, such as “5 PM – 8 PM”.
    var activeHours: String {
        func words(from hour: Int) -> Int { (0..<3).reduce(0) { $0 + hourlyWords[(hour + $1) % 24] } }
        let first = (0..<24).max { words(from: $0) < words(from: $1) } ?? 9
        return "\(hourText(first))\u{00A0}–\u{00A0}\(hourText(first + 3))"
    }

    private func hourText(_ hour: Int) -> String {
        // AM and PM even on 24-hour Macs.
        var locale = Locale.Components(locale: .current)
        locale.hourCycle = .oneToTwelve
        let style = Date.FormatStyle(locale: Locale(components: locale), calendar: calendar, timeZone: calendar.timeZone).hour()
        let time = calendar.date(bySettingHour: hour % 24, minute: 0, second: 0, of: firstDay) ?? firstDay
        return time.formatted(style).replacing(" ", with: "\u{00A0}")
    }

    func date(ofDay index: Int) -> Date {
        calendar.date(byAdding: .day, value: index, to: firstDay) ?? firstDay
    }
}

enum YearInReviewDaypart: Int, CaseIterable, Sendable {
    case morning, afternoon, evening, night

    var hours: [Int] {
        switch self {
        case .morning: return Array(5..<12)
        case .afternoon: return Array(12..<17)
        case .evening: return Array(17..<22)
        case .night: return [22, 23, 0, 1, 2, 3, 4]
        }
    }

    init(hourlyWords: [Int]) {
        func words(_ part: Self) -> Int {
            part.hours.reduce(0) { $0 + (hourlyWords.indices.contains($1) ? hourlyWords[$1] : 0) }
        }
        self = Self.allCases.max { words($0) < words($1) } ?? .morning
    }

    func share(of hourlyWords: [Int]) -> Double {
        let total = hourlyWords.reduce(0, +)
        guard total > 0 else { return 0 }
        return Double(hours.reduce(0) { $0 + hourlyWords[$1] }) / Double(total)
    }
}

enum YearInReviewAvailability {
    static let minimumWords = 30_000
    static let minimumDays = 30

    /// December offers this year, January the last one.
    static func seasonYear(at date: Date, calendar: Calendar = DashboardPeriodWindows.dashboardCalendar()) -> Int? {
        let parts = calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return nil }
        switch month {
        case 12: return year
        case 1: return year - 1
        default: return nil
        }
    }

    static func year(
        dailyActivity: [DashboardProductivityPoint],
        at date: Date = Date(),
        calendar: Calendar = DashboardPeriodWindows.dashboardCalendar()
    ) -> Int? {
        guard let year = seasonYear(at: date, calendar: calendar),
            let first = dailyActivity.first(where: { $0.words > 0 }),
            let days = calendar.dateComponents([.day], from: first.date, to: date).day,
            days >= minimumDays
        else { return nil }

        let words = dailyActivity.lazy
            .filter { calendar.component(.year, from: $0.date) == year }
            .reduce(0) { $0 + $1.words }
        return words >= minimumWords ? year : nil
    }
}

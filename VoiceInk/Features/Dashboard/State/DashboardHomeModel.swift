import Foundation

struct DashboardHomeModel {
    /// A highlighted value in the story sentence.
    enum StoryToken: Equatable {
        case words(String)
        case change(String, isUp: Bool)
        /// A lime highlight without an arrow, such as time saved.
        case highlight(String)
        case app(bundleID: String, name: String)
        case time(String)
    }

    enum StoryPiece: Equatable {
        case text(String)
        case token(StoryToken)
    }

    struct Day: Identifiable {
        let date: Date
        let label: String
        let words: Int
        /// The same weekday one week earlier.
        let previousWords: Int
        let isToday: Bool

        var id: Date { date }
    }

    struct App: Identifiable {
        let bundleID: String
        let name: String
        let words: Int
        /// Share of words with a known app; older dictations have none.
        let share: Double
        /// Share of all the period's words, including those with no app.
        let wordShare: Double

        var id: String { bundleID }
    }

    /// The two busiest hours of the week, for the story.
    struct Peak {
        let startHour: Int
        let endHour: Int
    }

    struct StreakDay: Identifiable {
        enum State {
            case active
            case inactive
            case today(isActive: Bool)
        }

        let date: Date
        let label: String
        let state: State

        var id: Date { date }
    }

    /// Median wait from the end of a recording to finished text, matching the AI Model Performance chart.
    struct Wait {
        /// Over every timed dictation.
        let typical: TimeInterval
        /// Dictations that skipped AI; nil when none did.
        let withoutAI: TimeInterval?
        /// Dictations AI enhanced; nil when none did.
        let withAI: TimeInterval?

        init?(_ activity: DashboardPeriodActivity) {
            guard let typical = ModelTimeHistogram.median(of: activity.allWaitHistogram) else { return nil }
            self.typical = typical
            withoutAI = activity.plainWaitHistogram.flatMap(ModelTimeHistogram.median(of:))
            withAI = activity.enhancedWaitHistogram.flatMap(ModelTimeHistogram.median(of:))
        }
    }

    static let maximumApps = 4

    let hasData: Bool
    let weekWords: Int
    let weekSessions: Int
    let change: Double?
    let days: [Day]
    let apps: [App]
    let peak: Peak?
    let streakDays: Int
    let streakWeek: [StreakDay]
    let todayWords: Int
    let wait: Wait?
    let allTimeSaved: TimeInterval
    let weekSaved: TimeInterval
    let totalWords: Int

    init(summary: DashboardStatsSummary, now: Date = Date()) {
        let calendar = DashboardPeriodWindows.dashboardCalendar()
        let highlights = summary.highlights
        let todayStart = calendar.startOfDay(for: highlights?.lastDay ?? now)

        hasData = summary.totalCount > 0
        weekWords = summary.recentSevenDayWords
        weekSessions = summary.recentSevenDayCount
        totalWords = summary.totalWords
        // The same comparison Insights makes for its 7-day period.
        change = InsightsPeriodModel.change(highlights?.dailyWords ?? [], days: 7)

        allTimeSaved = DashboardTimeSaving.timeSaved(words: summary.totalWords, duration: summary.totalDuration)
        weekSaved = DashboardTimeSaving.timeSaved(
            words: summary.recentSevenDayWords,
            duration: summary.recentSevenDayDuration
        )

        let dailyWords = highlights?.dailyWords ?? []
        let dailySessions = highlights?.dailySessions ?? []

        /// Words on the day `daysAgo` days before today, or 0 outside the history.
        func words(daysAgo: Int) -> Int {
            let index = dailyWords.count - 1 - daysAgo
            return dailyWords.indices.contains(index) ? dailyWords[index] : 0
        }

        func sessions(daysAgo: Int) -> Int {
            let index = dailySessions.count - 1 - daysAgo
            return dailySessions.indices.contains(index) ? dailySessions[index] : 0
        }

        days = (0..<7).reversed().map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: todayStart) ?? todayStart
            return Day(
                date: date,
                label: daysAgo == 0
                    ? String(localized: "Today")
                    : date.formatted(.dateTime.weekday(.abbreviated)),
                words: words(daysAgo: daysAgo),
                previousWords: words(daysAgo: daysAgo + 7),
                isToday: daysAgo == 0
            )
        }

        apps = Self.topApps(summary.activity(for: .lastSevenDays), totalWords: summary.recentSevenDayWords)
        peak = Self.peak(summary.lastSevenDayPeakHours, weekWords: summary.recentSevenDayWords)

        streakDays = highlights?.currentStreak ?? 0
        streakWeek = Self.lastSevenDays(endingOn: todayStart, calendar: calendar) { daysAgo in
            sessions(daysAgo: daysAgo) > 0
        }

        todayWords = summary.todayWords

        // Like every other Home tile, the last 7 days only.
        wait = Wait(summary.activity(for: .lastSevenDays))
    }

    // MARK: Story

    /// The story at the top of Home, built from localized templates so translators can reorder them.
    var story: [StoryPiece] {
        guard hasData else {
            return [.text(String(localized: "Your story starts with your first dictation."))]
        }

        guard weekWords > 0 else {
            return Self.pieces(
                String(localized: "You've saved %@ with VoiceInk so far. Dictate something to start this week's story.", comment: "Dashboard story when nothing was dictated in the last 7 days. %@ is a duration such as '3h 20m'."),
                [.words(Formatters.formattedSavedTime(allTimeSaved))]
            )
        }

        let words = StoryToken.words(String(localized: "\(Formatters.formattedNumber(weekWords)) words"))
        var result: [StoryPiece]

        if let change, abs(change) >= InsightsFormat.flatChangeThreshold {
            result = Self.pieces(
                String(localized: "In the last 7 days you spoke %1$@, %2$@ than the week before.", comment: "Dashboard story. %1$@ is a word count such as '1,234 words', %2$@ is a change such as '27% more' or '12% less'."),
                [words, Self.changeToken(change)]
            )
        } else if change != nil {
            result = Self.pieces(
                String(localized: "In the last 7 days you spoke %@, about as much as the week before.", comment: "Dashboard story. %@ is a word count such as '1,234 words'."),
                [words]
            )
        } else {
            result = Self.pieces(
                String(localized: "In the last 7 days you spoke %@.", comment: "Dashboard story. %@ is a word count such as '1,234 words'."),
                [words]
            )
        }

        result += Self.appsAndTimeStory(apps: apps, peak: peak)
        return result
    }

    /// "27% more" or "12% less", with an arrow.
    static func changeToken(_ change: Double) -> StoryToken {
        let amount = InsightsFormat.percent(abs(change))
        return .change(
            change > 0
                ? String(localized: "\(amount) more", comment: "Dashboard story highlight, such as '27% more'.")
                : String(localized: "\(amount) less", comment: "Dashboard story highlight, such as '12% less'."),
            isUp: change > 0
        )
    }

    /// Where the words went and when, after the opening sentence. Also used by Insights.
    static func appsAndTimeStory(apps: [App], peak: Peak?) -> [StoryPiece] {
        let time = peak.map { peak in
            StoryToken.time(String(
                localized: "\(Self.hourText(peak.startHour)) and \(Self.hourText(peak.endHour))",
                comment: "Dashboard story highlight for a time range, such as '10 AM and 12 PM'."
            ))
        }
        // Name apps only when most words have one; older dictations don't.
        let coverage = apps.first.map { $0.share > 0 ? $0.wordShare / $0.share : 0 } ?? 0
        guard coverage >= 0.5 else { return Self.timeStory(time) }

        let appTokens = apps.prefix(2).map { StoryToken.app(bundleID: $0.bundleID, name: $0.name) }
        let topShare = apps.prefix(2).reduce(0) { $0 + $1.wordShare }

        switch (appTokens.count, time) {
        case (2, let time?) where topShare >= 0.5:
            return Self.pieces(
                String(localized: " Most of it went into %1$@ and %2$@, usually between %3$@.", comment: "Dashboard story. %1$@ and %2$@ are app names, %3$@ is a time range such as '10 AM and 12 PM'. Keep the leading space unless your language has no spaces between sentences."),
                appTokens + [time]
            )
        case (2, nil) where topShare >= 0.5:
            return Self.pieces(
                String(localized: " Most of it went into %1$@ and %2$@.", comment: "Dashboard story. %1$@ and %2$@ are app names. Keep the leading space unless your language has no spaces between sentences."),
                appTokens
            )
        case (2, _):
            return Self.pieces(
                String(localized: " Your top apps were %1$@ and %2$@.", comment: "Dashboard story. %1$@ and %2$@ are app names. Keep the leading space unless your language has no spaces between sentences."),
                appTokens
            ) + Self.timeStory(time)
        case (1, let time?) where topShare >= 0.5:
            return Self.pieces(
                String(localized: " Most of it went into %1$@, usually between %2$@.", comment: "Dashboard story. %1$@ is an app name, %2$@ is a time range such as '10 AM and 12 PM'. Keep the leading space unless your language has no spaces between sentences."),
                appTokens + [time]
            )
        case (1, nil) where topShare >= 0.5:
            return Self.pieces(
                String(localized: " Most of it went into %@.", comment: "Dashboard story. %@ is an app name. Keep the leading space unless your language has no spaces between sentences."),
                appTokens
            )
        default:
            return Self.timeStory(time)
        }
    }

    private static func timeStory(_ time: StoryToken?) -> [StoryPiece] {
        guard let time else { return [] }
        return Self.pieces(
            String(localized: " You talked most between %@.", comment: "Dashboard story. %@ is a time range such as '10 AM and 12 PM'. Keep the leading space unless your language has no spaces between sentences."),
            [time]
        )
    }

    /// The story as plain text, for VoiceOver.
    var storyText: String {
        Self.plainText(story)
    }

    static func plainText(_ pieces: [StoryPiece]) -> String {
        pieces.map { piece in
            switch piece {
            case .text(let text):
                return text
            case .token(.words(let text)), .token(.time(let text)), .token(.app(_, let text)),
                .token(.highlight(let text)):
                return text
            case .token(.change(let text, _)):
                return text
            }
        }
        .joined()
    }

    /// Splits a template into text and tokens: `%@`, numbered `%2$@`, and `%%` for a percent sign.
    static func pieces(_ template: String, _ tokens: [StoryToken]) -> [StoryPiece] {
        var result: [StoryPiece] = []
        var text = ""
        var nextToken = 0

        func flushText() {
            guard !text.isEmpty else { return }
            result.append(.text(text))
            text = ""
        }

        var index = template.startIndex
        while index < template.endIndex {
            let rest = template[index...]
            if rest.hasPrefix("%%") {
                text.append("%")
                index = template.index(index, offsetBy: 2)
            } else if let match = placeholder(at: rest) {
                let tokenIndex = match.position.map { $0 - 1 } ?? nextToken
                nextToken = tokenIndex + 1
                if tokens.indices.contains(tokenIndex) {
                    flushText()
                    result.append(.token(tokens[tokenIndex]))
                }
                index = template.index(index, offsetBy: match.length)
            } else {
                text.append(template[index])
                index = template.index(after: index)
            }
        }
        flushText()
        return result
    }

    /// Reads `%@` or a numbered `%2$@` at the start of `text`.
    private static func placeholder(at text: Substring) -> (position: Int?, length: Int)? {
        guard text.hasPrefix("%") else { return nil }
        let afterPercent = text.dropFirst()
        let digits = afterPercent.prefix { $0.isASCII && $0.isNumber }
        if digits.isEmpty {
            return afterPercent.hasPrefix("@") ? (nil, 2) : nil
        }
        guard afterPercent.dropFirst(digits.count).hasPrefix("$@"), let position = Int(digits), position > 0 else {
            return nil
        }
        return (position, digits.count + 3)
    }

    // MARK: Formatting

    private static let hourFormatter: DateFormatter = {
        let formatter = Formatters.localizedHourFormatter(calendar: DashboardPeriodWindows.dashboardCalendar())
        // A bare "22" reads as a number, so 24-hour clocks get minutes: "22:00".
        let hourPattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? ""
        if !hourPattern.contains("h"), !hourPattern.contains("K") {
            formatter.setLocalizedDateFormatFromTemplate("Hm")
        }
        return formatter
    }()

    /// An hour of the day in the user's clock style, such as "10 PM" or "22:00".
    static func hourText(_ hour: Int) -> String {
        let calendar = DashboardPeriodWindows.dashboardCalendar()
        let date = calendar.date(
            bySettingHour: ((hour % 24) + 24) % 24,
            minute: 0,
            second: 0,
            of: Date()
        ) ?? Date()
        return hourFormatter.string(from: date)
    }

    // MARK: Rules

    /// The busiest apps, with their share of the words whose app is known and of all words.
    static func topApps(_ activity: DashboardPeriodActivity, totalWords: Int) -> [App] {
        let apps = (activity.appUsage ?? [:]).values.filter { $0.words > 0 }
        let known = apps.reduce(0) { $0 + $1.words }
        let total = max(known, totalWords)
        guard known > 0 else { return [] }

        return apps
            .sorted {
                $0.words == $1.words
                    ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    : $0.words > $1.words
            }
            .prefix(maximumApps)
            .map {
                App(
                    bundleID: $0.bundleID,
                    name: $0.name,
                    words: $0.words,
                    share: Double($0.words) / Double(known),
                    wordShare: Double($0.words) / Double(total)
                )
            }
    }

    static func peak(_ summary: DashboardPeakHoursSummary, weekWords: Int) -> Peak? {
        guard summary.hasData, summary.wordCount > 0, weekWords > 0 else { return nil }
        return Peak(startHour: summary.startHour, endHour: summary.endHour)
    }

    /// The last 7 days, oldest first, each marked active or quiet, with today last.
    private static func lastSevenDays(
        endingOn today: Date,
        calendar: Calendar,
        isActive: (_ daysAgo: Int) -> Bool
    ) -> [StreakDay] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols

        return (0..<7).reversed().compactMap { daysAgo in
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { return nil }
            let weekday = calendar.component(.weekday, from: date)
            let label = symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
            let state: StreakDay.State = daysAgo == 0
                ? .today(isActive: isActive(0))
                : (isActive(daysAgo) ? .active : .inactive)
            return StreakDay(date: date, label: label, state: state)
        }
    }
}

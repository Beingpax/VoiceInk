import Foundation

/// A highlighted fact in the Insights summary sentence. Each one opens its own detail.
enum InsightsSummaryFactKind: String, CaseIterable, Sendable {
    case mode
    case streak
    case speed

    static let urlScheme = "voiceink-insight"

    var url: URL? {
        URL(string: "\(Self.urlScheme)://\(rawValue)")
    }

    init?(url: URL) {
        guard url.scheme == Self.urlScheme, let host = url.host(), let kind = Self(rawValue: host) else {
            return nil
        }
        self = kind
    }
}

struct InsightModeCount: Equatable, Sendable {
    let name: String
    let count: Int
}

extension DashboardPeriodActivity {
    /// Modes ordered by session count, most used first, then by name.
    var rankedModes: [InsightModeCount] {
        modeSessionCounts
            .map { InsightModeCount(name: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                lhs.count == rhs.count
                    ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                    : lhs.count > rhs.count
            }
    }
}

/// How much of the transcribed audio stayed on this Mac.
struct InsightsLocalShare: Equatable, Sendable {
    let fraction: Double
    let cloudAudio: TimeInterval
    let leadModelName: String
    let leadIsOnDevice: Bool

    init?(usage: ModelUsageSummary) {
        let models = usage.transcriptionModels
        let total = models.reduce(0) { $0 + $1.totalAudioDuration }
        guard total > 0, let lead = models.first else { return nil }

        let local = models
            .filter { ModelLocality.isOnDevice(transcriptionModelName: $0.name) }
            .reduce(0) { $0 + $1.totalAudioDuration }

        fraction = local / total
        cloudAudio = total - local
        leadModelName = lead.name
        leadIsOnDevice = ModelLocality.isOnDevice(transcriptionModelName: lead.name)
    }
}

/// Builds the summary sentence and fact details for one period from recorded stats.
struct InsightsSummaryModel {
    enum Segment: Equatable {
        case text(String)
        /// Bold, but not selectable.
        case emphasis(String)
        case fact(InsightsSummaryFactKind, String)
    }

    struct TopMode {
        let name: String
        let sessions: Int
        let totalSessions: Int
    }

    /// One day in the activity grid.
    struct ActivityDay: Identifiable {
        let date: Date
        let sessions: Int
        /// 0 for no dictations, then 1 to 4: brighter for busier days.
        let level: Int
        let isToday: Bool
        /// Later this week. Drawn empty.
        let isUpcoming: Bool

        var id: Date { date }
    }

    struct Streak {
        let days: Int
        let startDate: Date
        /// One column per week, oldest first, each starting on the calendar's first weekday.
        let weeks: [[ActivityDay]]
    }

    /// The text around each fact's chart.
    struct FactDetail {
        let title: String
        let value: String
        var caption: String? = nil
    }

    static let minimumSpeedSessions = 3
    /// The grid always shows at least this many weeks, even with less history.
    private static let minimumGridWeeks = 5

    let period: DashboardInsightPeriod
    let totals: DashboardMetricTotals
    let saved: TimeInterval
    /// Change against the window before this one: words for 7 days, time saved for 30 days.
    let change: Double?
    let modes: [InsightModeCount]
    let topMode: TopMode?
    let streak: Streak?
    let speedLead: ModelPerformanceSummary?
    let speedModels: [ModelPerformanceSummary]

    init?(summary: DashboardStatsSummary, period: DashboardInsightPeriod) {
        let totals = summary.totals(for: period)
        guard totals.count > 0 else { return nil }

        let calendar = DashboardPeriodWindows.dashboardCalendar()
        let highlights = summary.highlights.flatMap { $0.hasData ? $0 : nil }

        self.period = period
        self.totals = totals
        saved = DashboardTimeSaving.timeSaved(words: totals.words, duration: totals.duration)

        change = highlights.flatMap { Self.change(highlights: $0, period: period) }

        let activity = summary.activity(for: period)
        modes = activity.rankedModes
        if let first = modes.first, first.count > 0 {
            topMode = TopMode(name: first.name, sessions: first.count, totalSessions: activity.sessionCount)
        } else {
            topMode = nil
        }

        streak = highlights.flatMap { Self.streak(highlights: $0, calendar: calendar) }

        let performance = summary.modelPerformance(for: period)
        speedLead = performance
            .filter { $0.kind == .transcription }
            .sortedForPerformanceDisplay()
            .first { $0.sessionCount >= Self.minimumSpeedSessions && ($0.typicalDuration ?? 0) > 0 }
        speedModels = Self.speedModels(performance)
    }

    // MARK: Sentence

    var availableFacts: Set<InsightsSummaryFactKind> {
        var facts: Set<InsightsSummaryFactKind> = []
        if topMode != nil { facts.insert(.mode) }
        if streak != nil { facts.insert(.streak) }
        if speedLead != nil { facts.insert(.speed) }
        return facts
    }

    /// Each sentence is one localized template, so translators can reorder it.
    /// Sentences after the first start with their own space, which languages without spaces between sentences leave out.
    var segments: [Segment] {
        var result = openingSegments

        let streakText = streak.map { String(localized: "\($0.days)-day streak") }
        switch (topMode, streakText) {
        case let (topMode?, streakText?):
            result += Self.templateSegments(
                String(localized: " %1$@ was your most used mode, and you're on a %2$@.", comment: "Insights summary sentence. %1$@ is a mode name, %2$@ is a streak such as '5-day streak'. Keep the leading space unless your language has no spaces between sentences."),
                [.fact(.mode, topMode.name), .fact(.streak, streakText)]
            )
        case let (topMode?, nil):
            result += Self.templateSegments(
                String(localized: " %@ was your most used mode.", comment: "Insights summary sentence. %@ is a mode name. Keep the leading space unless your language has no spaces between sentences."),
                [.fact(.mode, topMode.name)]
            )
        case let (nil, streakText?):
            result += Self.templateSegments(
                String(localized: " You're on a %@.", comment: "Insights summary sentence. %@ is a streak such as '5-day streak'. Keep the leading space unless your language has no spaces between sentences."),
                [.fact(.streak, streakText)]
            )
        case (nil, nil):
            break
        }

        // The model name and its time are both links to the same processing-time detail.
        if let speedLead, let typical = speedLead.typicalDuration {
            result += Self.templateSegments(
                String(localized: " %1$@ typically transcribed a recording in %2$@.", comment: "Insights summary sentence. %1$@ is a model name, %2$@ is a duration. Keep the leading space unless your language has no spaces between sentences."),
                [.fact(.speed, speedLead.name), .fact(.speed, InsightsFormat.latency(typical))]
            )
        }

        return result
    }

    private var openingSegments: [Segment] {
        let words = String(localized: "\(Formatters.formattedNumber(totals.words)) words")
        let savedTime = Formatters.formattedSavedTime(saved)

        switch period {
        case .today:
            return Self.templateSegments(
                String(localized: "You've dictated **%@** today.", comment: "Insights summary sentence. %@ is a word count such as '1,234 words'. Text between ** is shown in bold."),
                [.value(words)]
            )
        case .lastSevenDays:
            guard let change else {
                return Self.templateSegments(
                    String(localized: "You dictated **%@** in the last 7 days.", comment: "Insights summary sentence. %@ is a word count such as '1,234 words'. Text between ** is shown in bold."),
                    [.value(words)]
                )
            }
            if abs(change) < InsightsFormat.flatChangeThreshold {
                return Self.templateSegments(
                    String(localized: "You dictated **about as much** as the 7 days before.", comment: "Insights summary sentence comparing words dictated with the previous 7 days. Text between ** is shown in bold."),
                    []
                )
            }
            let amount = InsightsFormat.percent(abs(change))
            return Self.templateSegments(
                change > 0
                    ? String(localized: "You dictated **%@ more** than the 7 days before.", comment: "Insights summary sentence. %@ is a percentage. Text between ** is shown in bold.")
                    : String(localized: "You dictated **%@ less** than the 7 days before.", comment: "Insights summary sentence. %@ is a percentage. Text between ** is shown in bold."),
                [.value(amount)]
            )
        case .lastThirtyDays:
            guard let change, abs(change) >= InsightsFormat.flatChangeThreshold else {
                return Self.templateSegments(
                    String(localized: "You saved **%@** in the last 30 days.", comment: "Insights summary sentence. %@ is a duration such as '3 hr'. Text between ** is shown in bold."),
                    [.value(savedTime)]
                )
            }
            let amount = InsightsFormat.percent(abs(change))
            return Self.templateSegments(
                change > 0
                    ? String(localized: "You saved **%1$@** in the last 30 days, %2$@ more than the 30 days before.", comment: "Insights summary sentence. %1$@ is a duration such as '3 hr', %2$@ is a percentage. Text between ** is shown in bold.")
                    : String(localized: "You saved **%1$@** in the last 30 days, %2$@ less than the 30 days before.", comment: "Insights summary sentence. %1$@ is a duration such as '3 hr', %2$@ is a percentage. Text between ** is shown in bold."),
                [.value(savedTime), .value(amount)]
            )
        case .thisYear:
            return Self.templateSegments(
                String(localized: "You've saved **%@** this year.", comment: "Insights summary sentence. %@ is a duration such as '3 hr'. Text between ** is shown in bold."),
                [.value(savedTime)]
            )
        case .allTime:
            return Self.templateSegments(
                String(localized: "You've saved **%@** with VoiceInk.", comment: "Insights summary sentence. %@ is a duration such as '3 hr'. Text between ** is shown in bold."),
                [.value(savedTime)]
            )
        }
    }

    /// A value placed into a summary template.
    enum TemplateArgument: Equatable {
        /// Plain text, or bold when it sits between `**` markers.
        case value(String)
        case fact(InsightsSummaryFactKind, String)
    }

    /// Splits a localized template into segments. `**` turns bold on and off, `%@` takes the next
    /// argument and `%2$@` a numbered one, `%%` is a literal percent sign.
    static func templateSegments(_ template: String, _ arguments: [TemplateArgument]) -> [Segment] {
        var result: [Segment] = []
        var text = ""
        var isEmphasized = false
        var nextArgument = 0

        func flushText() {
            guard !text.isEmpty else { return }
            result.append(isEmphasized ? .emphasis(text) : .text(text))
            text = ""
        }

        var index = template.startIndex
        while index < template.endIndex {
            let rest = template[index...]
            if rest.hasPrefix("**") {
                flushText()
                isEmphasized.toggle()
                index = template.index(index, offsetBy: 2)
            } else if rest.hasPrefix("%%") {
                text.append("%")
                index = template.index(index, offsetBy: 2)
            } else if let match = Self.placeholder(at: rest) {
                let argumentIndex = match.position.map { $0 - 1 } ?? nextArgument
                nextArgument = argumentIndex + 1
                if arguments.indices.contains(argumentIndex) {
                    switch arguments[argumentIndex] {
                    case .value(let value):
                        text += value
                    case .fact(let kind, let value):
                        flushText()
                        result.append(.fact(kind, value))
                    }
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

    // MARK: Fact details

    func detail(for fact: InsightsSummaryFactKind) -> FactDetail {
        switch fact {
        case .mode:
            guard let topMode else { return FactDetail(title: "", value: "", caption: "") }
            let share = topMode.totalSessions > 0
                ? InsightsFormat.percent(Double(topMode.sessions) / Double(topMode.totalSessions))
                : "–"
            return FactDetail(
                title: String(localized: "Sessions by mode"),
                value: topMode.name,
                caption: String(localized: "\(topMode.name) had \(topMode.sessions) of your \(topMode.totalSessions) sessions, \(share) of the total.")
            )
        case .streak:
            guard let streak else { return FactDetail(title: "", value: "", caption: "") }
            return FactDetail(
                title: String(localized: "Daily streak"),
                value: String(localized: "\(streak.days) days")
            )
        case .speed:
            guard let speedLead else { return FactDetail(title: "", value: "", caption: "") }
            return FactDetail(
                title: String(localized: "Typical processing time"),
                value: InsightsFormat.latency(speedLead.typicalDuration)
            )
        }
    }

    var eyebrow: String {
        switch period {
        case .today: return String(localized: "Today so far")
        case .lastSevenDays: return String(localized: "Your last 7 days")
        case .lastThirtyDays: return String(localized: "Your last 30 days")
        case .thisYear: return String(localized: "Your year so far")
        case .allTime: return String(localized: "Since you started")
        }
    }

    // MARK: Rules

    private static func change(highlights: DashboardHighlightData, period: DashboardInsightPeriod) -> Double? {
        let dayCount: Int
        switch period {
        case .lastSevenDays: dayCount = 7
        case .lastThirtyDays: dayCount = 30
        case .today, .thisYear, .allTime: return nil
        }
        guard highlights.dailyWords.count >= dayCount * 2,
            highlights.dailyAudioDuration.count >= dayCount * 2
        else {
            return nil
        }

        func total(_ days: ArraySlice<Int>, _ audio: ArraySlice<TimeInterval>) -> Double {
            if period == .lastSevenDays {
                return Double(days.reduce(0, +))
            }
            return DashboardTimeSaving.timeSaved(words: days.reduce(0, +), duration: audio.reduce(0, +))
        }

        let current = total(highlights.dailyWords.suffix(dayCount), highlights.dailyAudioDuration.suffix(dayCount))
        let previous = total(
            highlights.dailyWords.dropLast(dayCount).suffix(dayCount),
            highlights.dailyAudioDuration.dropLast(dayCount).suffix(dayCount)
        )
        return previous > 0 ? current / previous - 1 : nil
    }

    private static func streak(highlights: DashboardHighlightData, calendar: Calendar) -> Streak? {
        let days = highlights.currentStreak
        guard days >= 2 else { return nil }

        // The streak counts from yesterday when nothing has been dictated today yet.
        let isActiveToday = (highlights.dailySessions.last ?? 0) > 0
        let lastActiveDay = isActiveToday
            ? highlights.lastDay
            : calendar.date(byAdding: .day, value: -1, to: highlights.lastDay) ?? highlights.lastDay
        let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: lastActiveDay) ?? lastActiveDay

        return Streak(
            days: days,
            startDate: startDate,
            weeks: activityWeeks(highlights: highlights, calendar: calendar)
        )
    }

    /// Weeks from the first with history through this week, each day leveled against the busiest.
    private static func activityWeeks(highlights: DashboardHighlightData, calendar: Calendar) -> [[ActivityDay]] {
        let sessions = highlights.dailySessions
        let today = calendar.startOfDay(for: highlights.lastDay)
        guard !sessions.isEmpty,
            let thisWeekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start
        else {
            return []
        }

        // Start at the first day with a dictation, but never show fewer than the minimum weeks.
        let firstActiveDaysAgo = sessions.firstIndex { $0 > 0 }.map { sessions.count - 1 - $0 } ?? 0
        let firstActiveDay = calendar.date(byAdding: .day, value: -firstActiveDaysAgo, to: today) ?? today
        let firstActiveWeekStart = calendar.dateInterval(of: .weekOfYear, for: firstActiveDay)?.start ?? thisWeekStart
        let minimumStart =
            calendar.date(byAdding: .weekOfYear, value: -(minimumGridWeeks - 1), to: thisWeekStart) ?? thisWeekStart
        let gridStart = min(firstActiveWeekStart, minimumStart)

        let weekCount = (calendar.dateComponents([.weekOfYear], from: gridStart, to: thisWeekStart).weekOfYear ?? 0) + 1
        let busiest = max(sessions.max() ?? 0, 1)

        // Step by day instead of asking the calendar for every square.
        let gridStartDaysAgo = calendar.dateComponents([.day], from: gridStart, to: today).day ?? 0

        return (0..<max(weekCount, 1)).map { week in
            (0..<7).compactMap { weekday -> ActivityDay? in
                let offset = week * 7 + weekday
                // Whole days from a start of day stay on day starts, even across DST.
                guard let day = calendar.date(byAdding: .day, value: offset, to: gridStart) else {
                    return nil
                }
                let daysAgo = gridStartDaysAgo - offset
                let index = sessions.count - 1 - daysAgo
                let count = daysAgo >= 0 && sessions.indices.contains(index) ? sessions[index] : 0
                return ActivityDay(
                    date: day,
                    sessions: count,
                    level: activityLevel(sessions: count, busiest: busiest),
                    isToday: daysAgo == 0,
                    isUpcoming: daysAgo < 0
                )
            }
        }
    }

    /// 0 for an empty day, then 1 to 4. The square root keeps one very busy day from dimming the rest.
    private static func activityLevel(sessions: Int, busiest: Int) -> Int {
        guard sessions > 0 else { return 0 }
        let ratio = (Double(sessions) / Double(busiest)).squareRoot()
        return min(4, max(1, Int((ratio * 4).rounded(.up))))
    }

    /// The most used transcription and enhancement models that have timing data.
    private static func speedModels(_ performance: [ModelPerformanceSummary]) -> [ModelPerformanceSummary] {
        let timed = performance.filter { ($0.typicalDuration ?? 0) > 0 }.sortedForPerformanceDisplay()
        return Array(timed.filter { $0.kind == .transcription }.prefix(3))
            + Array(timed.filter { $0.kind == .enhancement }.prefix(3))
    }
}

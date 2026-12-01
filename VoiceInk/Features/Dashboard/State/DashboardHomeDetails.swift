import Foundation

struct DashboardHomeDetails {
    static let wordsPerPage = 500

    struct ModeLength: Identifiable {
        let name: String
        let wordsPerDictation: Int

        var id: String { name }
    }

    /// The median and the busiest day among active days of the last 30, today excluded.
    struct TypicalDay {
        let typical: Int
        let best: Int
    }

    struct Daypart: Identifiable {
        enum Kind: CaseIterable {
            case morning, afternoon, evening, night
        }

        let kind: Kind
        let fraction: Double

        var id: Kind { kind }
    }

    /// Whether recordings worked end to end: transcription, and AI enhancement when it ran.
    /// Cancellations are the user's choice, so they aren't counted.
    struct Reliability {
        enum Outcome {
            case finished
            case failed
            /// Transcribed, but AI enhancement failed, so the text was left as spoken.
            case enhancementFailed
        }

        /// Recordings that produced text, including those whose enhancement failed.
        let completed: Int
        let failed: Int
        let enhancementFailed: Int
        let canceled: Int
        /// Every attempted recording in time order.
        var outcomes: [Outcome] = []

        var problems: Int { failed + enhancementFailed }

        /// Recordings that worked end to end, out of those that weren't cancelled.
        var successRate: Double? {
            let attempted = completed + failed
            return attempted > 0 ? Double(completed - enhancementFailed) / Double(attempted) : nil
        }
    }

    struct Milestone: Identifiable {
        let words: Int
        /// The day the running total reached `words`.
        let date: Date

        var id: Int { words }
    }

    struct Journey {
        let firstDay: Date
        let dayCount: Int
        let totalWords: Int
        /// Every milestone passed so far, oldest first.
        let passed: [Milestone]
        let next: Int
        /// Days to `next` at the last two weeks' pace; nil without dictation in that time.
        let daysToNext: Int?
        /// The average days between the last few milestones; nil until there are two.
        let averageMilestoneGap: Int?

        var wordsToNext: Int {
            max(next - totalWords, 0)
        }

        /// How far from the last milestone passed (or zero) toward the next.
        var progressToNext: Double {
            let floor = passed.last?.words ?? 0
            return min(max(Double(totalWords - floor) / Double(max(next - floor, 1)), 0), 1)
        }
    }

    /// The milestones in order. Past the last one they continue every `milestoneStep` words.
    static let milestoneLadder = [
        20_000, 50_000, 100_000, 200_000, 500_000, 750_000,
        1_000_000, 1_200_000, 1_500_000, 2_000_000, 2_500_000, 3_000_000,
        4_000_000, 5_000_000, 7_500_000, 10_000_000, 15_000_000,
    ]
    static let milestoneStep = 5_000_000
    private static let paceWindowDays = 14
    private static let averagedMilestoneGaps = 3

    /// Words in the last 7 days, shown as pages of `wordsPerPage`.
    let words: Int

    var pages: Double { Double(words) / Double(Self.wordsPerPage) }
    let sessions: Int
    let enhancedSessions: Int
    let reliability: Reliability?
    let modeLengths: [ModeLength]
    let typicalDay: TypicalDay?
    let dayparts: [Daypart]

    private static let minimumTypicalDays = 3

    init(summary: DashboardStatsSummary) {
        let week = summary.activity(for: .lastSevenDays)
        let dailyWords = summary.highlights?.dailyWords ?? []

        words = summary.recentSevenDayWords
        sessions = week.sessionCount
        enhancedSessions = week.enhancedSessionCount

        let rankedModes = week.rankedModes
        modeLengths = Array(
            rankedModes.compactMap { mode -> ModeLength? in
                guard mode.count > 0, let words = week.modeWordCounts?[mode.name] else { return nil }
                return ModeLength(name: mode.name, wordsPerDictation: Int((Double(words) / Double(mode.count)).rounded()))
            }
            .prefix(DashboardHomeModel.maximumApps)
        )
        .sorted { $0.wordsPerDictation > $1.wordsPerDictation }

        let failed = summary.recentFailedCount ?? 0
        let canceled = summary.recentCanceledCount ?? 0
        reliability = week.sessionCount + failed + canceled > 0
            ? Reliability(
                completed: week.sessionCount,
                failed: failed,
                enhancementFailed: week.failedEnhancementCount,
                canceled: canceled,
                outcomes: Self.outcomes(sessions: summary.recentSessions ?? [], failed: summary.recentFailureDates ?? [])
            )
            : nil

        typicalDay = Self.typicalDay(history: dailyWords)
        dayparts = Self.dayparts(summary.lastSevenDayPeakHours)
    }

    var enhancedFraction: Double? {
        sessions > 0 ? Double(enhancedSessions) / Double(sessions) : nil
    }

    // MARK: Rules

    /// Merges finished and failed recordings by time.
    private static func outcomes(sessions: [DashboardSessionSample], failed: [Date]) -> [Reliability.Outcome] {
        let finished = sessions.map { ($0.timestamp, $0.enhancementFailed ? Reliability.Outcome.enhancementFailed : .finished) }
        return (finished + failed.map { ($0, Reliability.Outcome.failed) })
            .sorted { $0.0 < $1.0 }
            .map { $0.1 }
    }

    private static func typicalDay(history: [Int]) -> TypicalDay? {
        let active = history.dropLast().suffix(30).filter { $0 > 0 }.sorted()
        guard active.count >= minimumTypicalDays, let best = active.last else { return nil }
        let middle = active.count / 2
        let median = active.count.isMultiple(of: 2) ? (active[middle - 1] + active[middle]) / 2 : active[middle]
        return TypicalDay(typical: median, best: best)
    }

    /// Morning 5–12, afternoon 12–17, evening 17–22 and night 22–5.
    private static func dayparts(_ peak: DashboardPeakHoursSummary) -> [Daypart] {
        var words: [Daypart.Kind: Int] = [:]
        for point in peak.hourlyActivity {
            let kind: Daypart.Kind
            switch point.hour {
            case 5..<12: kind = .morning
            case 12..<17: kind = .afternoon
            case 17..<22: kind = .evening
            default: kind = .night
            }
            words[kind, default: 0] += point.wordCount
        }
        let total = words.values.reduce(0, +)
        guard total > 0 else { return [] }
        return Daypart.Kind.allCases.map { Daypart(kind: $0, fraction: Double(words[$0] ?? 0) / Double(total)) }
    }

    /// Every milestone passed with the day it was reached, the next one ahead, and the pace toward it.
    /// "Since you started" covers all time, whatever the period.
    static func journey(summary: DashboardStatsSummary) -> Journey? {
        let days = summary.allTimeDailyActivity
        guard summary.totalWords > 0, let first = days.first?.date else { return nil }
        let calendar = DashboardPeriodWindows.dashboardCalendar()
        let today = calendar.startOfDay(for: summary.highlights?.lastDay ?? Date())

        var pending = passedMilestones(upTo: summary.totalWords)[...]
        var passed: [Milestone] = []
        var running = 0
        for day in days {
            running += day.words
            while let target = pending.first, running >= target {
                passed.append(Milestone(words: target, date: day.date))
                pending = pending.dropFirst()
            }
        }
        // Daily totals can trail the overall count; date any leftovers today.
        passed += pending.map { Milestone(words: $0, date: today) }

        let next = nextMilestone(after: summary.totalWords)
        let paceStart = calendar.date(byAdding: .day, value: -(paceWindowDays - 1), to: today) ?? today
        let recentWords = days.filter { $0.date >= paceStart }.reduce(0) { $0 + $1.words }
        let daysToNext = recentWords > 0
            ? max(Int((Double(next - summary.totalWords) * Double(paceWindowDays) / Double(recentWords)).rounded(.up)), 1)
            : nil

        let recentDates = passed.suffix(averagedMilestoneGaps + 1).map(\.date)
        let gaps = zip(recentDates, recentDates.dropFirst()).compactMap {
            calendar.dateComponents([.day], from: $0, to: $1).day
        }
        let averageGap = gaps.isEmpty ? nil : gaps.reduce(0, +) / gaps.count

        let dayCount = (calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: today).day ?? 0) + 1
        return Journey(
            firstDay: first,
            dayCount: max(dayCount, 1),
            totalWords: summary.totalWords,
            passed: passed,
            next: next,
            daysToNext: daysToNext,
            averageMilestoneGap: averageGap
        )
    }

    /// The milestone at `index`: the ladder, then every `milestoneStep` words after its last rung.
    static func milestone(at index: Int) -> Int {
        guard index >= milestoneLadder.count else { return milestoneLadder[index] }
        return milestoneLadder[milestoneLadder.count - 1] + (index - milestoneLadder.count + 1) * milestoneStep
    }

    /// 20K, 50K, 100K, 200K, 500K… up to `words`.
    static func passedMilestones(upTo words: Int) -> [Int] {
        var result: [Int] = []
        while milestone(at: result.count) <= words {
            result.append(milestone(at: result.count))
        }
        return result
    }

    static func nextMilestone(after words: Int) -> Int {
        milestone(at: passedMilestones(upTo: words).count)
    }
}

extension DashboardHomeDetails.Daypart.Kind {
    var title: String {
        switch self {
        case .morning: return String(localized: "Morning")
        case .afternoon: return String(localized: "Afternoon")
        case .evening: return String(localized: "Evening")
        case .night: return String(localized: "Night")
        }
    }

    var symbol: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }
}

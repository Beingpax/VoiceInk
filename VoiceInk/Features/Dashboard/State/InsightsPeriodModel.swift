import Foundation

struct InsightsPeriodModel {
    let period: DashboardInsightPeriod
    let totals: DashboardMetricTotals
    let saved: TimeInterval
    /// Words against the window before, for 7 and 30 days.
    let change: Double?
    let apps: [DashboardHomeModel.App]
    /// All-time words with a known app, which gates naming apps in the story.
    let trackedWords: Int
    let peak: DashboardHomeModel.Peak?
    let modes: [InsightModeWords]
    let wait: DashboardHomeModel.Wait?
    let sessions: Int
    let enhancedSessions: Int
    let localShare: InsightsLocalShare?
    let dayparts: [DashboardHomeDetails.Daypart]
    let reliability: DashboardHomeDetails.Reliability?

    init(summary: DashboardStatsSummary, period: DashboardInsightPeriod) {
        let activity = summary.activity(for: period)
        let totals = summary.totals(for: period)

        self.period = period
        self.totals = totals
        saved = DashboardTimeSaving.timeSaved(words: totals.words, duration: totals.duration)
        apps = DashboardHomeModel.topApps(activity, totalWords: totals.words)
        trackedWords = DashboardHomeModel.trackedWords(summary.activity(for: .allTime))
        peak = DashboardHomeModel.peak(summary.peakHours(for: period), weekWords: totals.words)
        modes = activity.modesByWords
        sessions = activity.sessionCount
        enhancedSessions = activity.enhancedSessionCount
        localShare = InsightsLocalShare(usage: summary.modelUsage(for: period))
        wait = DashboardHomeModel.Wait(activity)
        dayparts = DashboardHomeDetails.dayparts(summary.peakHours(for: period))
        reliability = Self.reliability(summary: summary, period: period, activity: activity)

        let dailyWords = summary.highlights?.dailyWords ?? []
        switch period {
        case .lastSevenDays: change = Self.change(dailyWords, days: 7)
        case .lastThirtyDays: change = Self.change(dailyWords, days: 30)
        case .today, .thisYear, .allTime: change = nil
        }
    }

    // MARK: Story

    var story: [DashboardHomeModel.StoryPiece] {
        guard totals.count > 0 else {
            return [.text(emptySentence)]
        }

        let words = DashboardHomeModel.StoryToken.words(String(localized: "\(Formatters.formattedNumber(totals.words)) words"))
        let savedToken = DashboardHomeModel.StoryToken.highlight(Formatters.formattedSavedTime(saved))
        var result: [DashboardHomeModel.StoryPiece]

        switch period {
        case .today:
            result = DashboardHomeModel.pieces(
                String(localized: "Today you've spoken %1$@ across %2$@.", comment: "Insights story. %1$@ is a word count such as '1,234 words', %2$@ is a count such as '19 dictations'."),
                [
                    words,
                    .words(
                        totals.count == 1
                            ? String(localized: "1 dictation")
                            : String(localized: "\(Formatters.formattedNumber(totals.count)) dictations")
                    ),
                ]
            )
        case .lastSevenDays:
            result = DashboardHomeModel.pieces(
                changeTemplate(
                    flat: String(localized: "In the last 7 days you spoke %@, about as much as the week before.", comment: "Dashboard story. %@ is a word count such as '1,234 words'."),
                    changed: String(localized: "In the last 7 days you spoke %1$@, %2$@ than the week before.", comment: "Dashboard story. %1$@ is a word count such as '1,234 words', %2$@ is a change such as '27% more' or '12% less'."),
                    plain: String(localized: "In the last 7 days you spoke %@.", comment: "Dashboard story. %@ is a word count such as '1,234 words'.")
                ),
                changeTokens(words)
            )
        case .lastThirtyDays:
            result = DashboardHomeModel.pieces(
                changeTemplate(
                    flat: String(localized: "In the last 30 days you spoke %@, about as much as the 30 days before.", comment: "Insights story. %@ is a word count such as '1,234 words'."),
                    changed: String(localized: "In the last 30 days you spoke %1$@, %2$@ than the 30 days before.", comment: "Insights story. %1$@ is a word count such as '1,234 words', %2$@ is a change such as '27% more' or '12% less'."),
                    plain: String(localized: "In the last 30 days you spoke %@.", comment: "Insights story. %@ is a word count such as '1,234 words'.")
                ),
                changeTokens(words)
            )
        case .thisYear:
            result = DashboardHomeModel.pieces(
                String(localized: "This year you've spoken %1$@ and saved %2$@.", comment: "Insights story. %1$@ is a word count such as '1,234 words', %2$@ is a duration such as '3h 20m'."),
                [words, savedToken]
            )
        case .allTime:
            result = DashboardHomeModel.pieces(
                String(localized: "Since you started, you've spoken %1$@ and saved %2$@.", comment: "Insights story. %1$@ is a word count such as '1,234 words', %2$@ is a duration such as '3h 20m'."),
                [words, savedToken]
            )
        }

        return result + DashboardHomeModel.appsAndTimeStory(apps: apps, peak: peak, trackedWords: trackedWords)
    }

    var storyText: String {
        DashboardHomeModel.plainText(story)
    }

    private var hasMeaningfulChange: Bool {
        guard let change else { return false }
        return abs(change) >= InsightsFormat.flatChangeThreshold
    }

    private func changeTemplate(flat: String, changed: String, plain: String) -> String {
        guard change != nil else { return plain }
        return hasMeaningfulChange ? changed : flat
    }

    private func changeTokens(_ words: DashboardHomeModel.StoryToken) -> [DashboardHomeModel.StoryToken] {
        guard let change, hasMeaningfulChange else { return [words] }
        return [words, DashboardHomeModel.changeToken(change)]
    }

    private var emptySentence: String {
        switch period {
        case .today: return String(localized: "Nothing dictated today yet.")
        case .lastSevenDays: return String(localized: "Nothing dictated in the last 7 days.")
        case .lastThirtyDays: return String(localized: "Nothing dictated in the last 30 days.")
        case .thisYear: return String(localized: "Nothing dictated this year yet.")
        case .allTime: return String(localized: "Your first dictation will show up here.")
        }
    }

    // MARK: Reliability

    /// Nil for older stats without per-period failure counts.
    private static func reliability(
        summary: DashboardStatsSummary,
        period: DashboardInsightPeriod,
        activity: DashboardPeriodActivity
    ) -> DashboardHomeDetails.Reliability? {
        guard let recorded = summary.periodRecordingOutcomes?[period.rawValue] else { return nil }

        // Only the last seven days keep each recording's time, so longer periods show counts alone.
        let windows = DashboardPeriodWindows()
        let timelineStart: Date?
        switch period {
        case .today: timelineStart = windows.todayInterval.start
        case .lastSevenDays: timelineStart = windows.recentSevenDayInterval.start
        case .lastThirtyDays, .thisYear, .allTime: timelineStart = nil
        }

        return DashboardHomeDetails.reliability(
            activity: activity,
            failed: recorded.failed,
            canceled: recorded.canceled,
            sessions: timelineStart.map { start in (summary.recentSessions ?? []).filter { $0.timestamp >= start } } ?? [],
            failures: timelineStart.map { start in (summary.recentFailureDates ?? []).filter { $0 >= start } } ?? []
        )
    }

    // MARK: Change

    /// Words in the last `days` days against the `days` before, or nil without enough history.
    static func change(_ daily: [Int], days: Int) -> Double? {
        guard daily.count >= days * 2 else { return nil }
        let current = daily.suffix(days).reduce(0, +)
        let previous = daily.dropLast(days).suffix(days).reduce(0, +)
        return previous > 0 ? Double(current) / Double(previous) - 1 : nil
    }
}

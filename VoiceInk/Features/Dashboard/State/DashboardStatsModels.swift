import Foundation
import SwiftData
import SwiftUI

enum DashboardInsightPeriod: String, CaseIterable, Identifiable, Sendable {
    case today
    case lastSevenDays
    case lastThirtyDays
    case thisYear
    case allTime

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .today: return "Today"
        case .lastSevenDays: return "Last 7 Days"
        case .lastThirtyDays: return "Last 30 Days"
        case .thisYear: return "This Year"
        case .allTime: return "All Time"
        }
    }

    /// Shorter label for the segmented period switcher.
    var shortTitle: LocalizedStringKey {
        switch self {
        case .today: return "Today"
        case .lastSevenDays: return "7 Days"
        case .lastThirtyDays: return "30 Days"
        case .thisYear: return "This Year"
        case .allTime: return "All Time"
        }
    }

    func startDate(now: Date, calendar: Calendar) -> Date? {
        let todayStart = calendar.startOfDay(for: now)

        switch self {
        case .today:
            return todayStart
        case .lastSevenDays:
            return calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        case .lastThirtyDays:
            return calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
        case .thisYear:
            return calendar.dateInterval(of: .year, for: now)?.start
        case .allTime:
            return nil
        }
    }

    func endDate(now: Date, calendar: Calendar) -> Date? {
        switch self {
        case .today:
            return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        case .lastSevenDays, .lastThirtyDays, .thisYear, .allTime:
            return nil
        }
    }

    var sessionMetricPredicate: Predicate<SessionMetric>? {
        let now = Date()
        let calendar = DashboardPeriodWindows.dashboardCalendar()
        guard let start = startDate(now: now, calendar: calendar) else {
            return nil
        }

        if let end = endDate(now: now, calendar: calendar) {
            return #Predicate<SessionMetric> { metric in
                metric.timestamp >= start && metric.timestamp < end
            }
        }

        return #Predicate<SessionMetric> { metric in
            metric.timestamp >= start
        }
    }
}

struct DashboardPeriodWindows {
    let now: Date
    let calendar: Calendar
    let todayInterval: DateInterval
    let recentSevenDayInterval: DateInterval
    let recentThirtyDayInterval: DateInterval
    let thisYearInterval: DateInterval
    let previousSevenDayInterval: DateInterval
    let previousThirtyDayInterval: DateInterval
    let thisYearStart: Date

    init(now: Date = Date(), calendar: Calendar = Self.dashboardCalendar()) {
        self.now = now
        self.calendar = calendar

        let todayStart = calendar.startOfDay(for: now)
        let recentSevenDayStart = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        let recentThirtyDayStart = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
        let thisYearStart = calendar.dateInterval(of: .year, for: now)?.start ?? now
        let previousSevenDayStart =
            calendar.date(byAdding: .day, value: -7, to: recentSevenDayStart) ?? recentSevenDayStart
        let previousThirtyDayStart =
            calendar.date(byAdding: .day, value: -30, to: recentThirtyDayStart) ?? recentThirtyDayStart

        self.thisYearStart = thisYearStart
        self.todayInterval = DateInterval(start: todayStart, end: now)
        self.recentSevenDayInterval = DateInterval(start: recentSevenDayStart, end: now)
        self.recentThirtyDayInterval = DateInterval(start: recentThirtyDayStart, end: now)
        self.thisYearInterval = DateInterval(start: thisYearStart, end: now)
        self.previousSevenDayInterval = DateInterval(start: previousSevenDayStart, end: recentSevenDayStart)
        self.previousThirtyDayInterval = DateInterval(start: previousThirtyDayStart, end: recentThirtyDayStart)
    }

    static func dashboardCalendar() -> Calendar {
        var calendar = Calendar.current
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }
}

struct DashboardMetricTotals: Codable, Equatable, Sendable {
    var count: Int = 0
    var words: Int = 0
    var duration: TimeInterval = 0
}

struct DashboardProductivityPoint: Codable, Equatable, Identifiable, Sendable {
    var id: Date { date }
    let date: Date
    let label: String
    let accessibilityLabel: String
    var words: Int = 0
}

enum ModelInsightKind: String, Codable, Sendable {
    case transcription
    case enhancement
}

struct ModelPerformanceSummary: Codable, Equatable, Identifiable, Sendable {
    var id: String { "\(kind.rawValue)-\(name)" }
    let kind: ModelInsightKind
    let name: String
    let sessionCount: Int
    let averageProcessingDuration: TimeInterval?
    var averageSpeedFactor: Double? = nil
    /// Processing-time percentiles. Optional for older snapshots.
    var fastProcessingDuration: TimeInterval? = nil
    var typicalProcessingDuration: TimeInterval? = nil
    var slowProcessingDuration: TimeInterval? = nil
    /// Sessions per `ModelTimeHistogram` bin. Optional for older snapshots.
    var processingHistogram: [Int]? = nil

    /// Median processing time, falling back to the average for older snapshots.
    var typicalDuration: TimeInterval? {
        typicalProcessingDuration ?? averageProcessingDuration
    }
}

/// Fixed log scale for processing times, shared by every model.
enum ModelTimeHistogram {
    static let lowerBound: TimeInterval = 0.02
    static let upperBound: TimeInterval = 60
    static let binCount = 64

    static func bin(for duration: TimeInterval) -> Int {
        let fraction = (log(max(duration, lowerBound)) - log(lowerBound)) / (log(upperBound) - log(lowerBound))
        return min(binCount - 1, max(0, Int(fraction * Double(binCount))))
    }

    /// The middle of a bin, in seconds.
    static func center(of bin: Int) -> TimeInterval {
        exp(log(lowerBound) + (Double(bin) + 0.5) / Double(binCount) * (log(upperBound) - log(lowerBound)))
    }
}

struct ModelUsageSummary: Codable, Equatable, Sendable {
    static let empty = ModelUsageSummary()

    var transcriptionModels: [TranscriptionModelUsage] = []
    var enhancementModels: [EnhancementTokenUsage] = []

    var hasData: Bool {
        !transcriptionModels.isEmpty || !enhancementModels.isEmpty
    }
}

struct TranscriptionModelUsage: Codable, Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let sessionCount: Int
    let totalAudioDuration: TimeInterval
    // Optional for older snapshots.
    var wordCount: Int? = nil
    /// Sessions per mode name. Sessions without a mode are not included.
    var modeSessionCounts: [String: Int]? = nil
    /// Sessions per enhancement model name. Sessions without enhancement are not included.
    var pairedEnhancementCounts: [String: Int]? = nil
}

struct EnhancementTokenUsage: Codable, Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let sessionCount: Int
    let estimatedTokens: Int
    /// Sessions per mode name. Sessions without a mode are not included.
    var modeSessionCounts: [String: Int]? = nil
}

/// Words and sessions for one app that dictations were pasted into.
struct DashboardAppUsage: Codable, Equatable, Identifiable, Sendable {
    var id: String { bundleID }
    let bundleID: String
    var name: String
    var words: Int = 0
    var sessions: Int = 0
}

/// Per-period activity that the Insights tiles need beyond the per-model summaries.
struct DashboardPeriodActivity: Codable, Equatable, Sendable {
    static let empty = DashboardPeriodActivity()

    /// Usage per app bundle ID. Optional for older snapshots.
    var appUsage: [String: DashboardAppUsage]? = nil
    /// Words per app bundle ID in the window just before this one (7 and 30 days only).
    var previousAppWords: [String: Int]? = nil

    var sessionCount = 0
    /// Sessions per mode name. Sessions without a mode are counted in `unassignedModeSessionCount`.
    var modeSessionCounts: [String: Int] = [:]
    var unassignedModeSessionCount = 0
    var enhancedSessionCount = 0
    var timedTranscriptionCount = 0
    var transcriptionDurationTotal: TimeInterval = 0
    var timedEnhancementCount = 0
    var enhancementDurationTotal: TimeInterval = 0

    /// Average transcription time per timed session.
    var averageTranscriptionDuration: TimeInterval {
        timedTranscriptionCount > 0 ? transcriptionDurationTotal / Double(timedTranscriptionCount) : 0
    }

    /// Average enhancement time over all timed sessions; skipped enhancement counts as zero.
    var averageEnhancementShare: TimeInterval {
        timedTranscriptionCount > 0 ? enhancementDurationTotal / Double(timedTranscriptionCount) : 0
    }

    /// Typical wait from the end of a recording to finished text.
    var averageWait: TimeInterval {
        averageTranscriptionDuration + averageEnhancementShare
    }
}

/// Daily history and streaks behind the Insights summary sentence.
struct DashboardHighlightData: Codable, Equatable, Sendable {
    /// 53 weeks, so the activity grid can show up to a year of history.
    static let dayCount = 371

    /// Start of the last day in the arrays (today).
    var lastDay: Date = .distantPast
    /// Oldest first. The last element is today.
    var dailyWords: [Int] = []
    var dailySessions: [Int] = []
    var dailyAudioDuration: [TimeInterval] = []
    var currentStreak = 0
    var longestStreak = 0

    var hasData: Bool {
        dailySessions.contains { $0 > 0 }
    }
}

extension Sequence where Element == ModelPerformanceSummary {
    func sortedForPerformanceDisplay() -> [ModelPerformanceSummary] {
        sorted { lhs, rhs in
            if lhs.sessionCount == rhs.sessionCount {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

            return lhs.sessionCount > rhs.sessionCount
        }
    }
}

struct DashboardHourlyActivityPoint: Codable, Equatable, Identifiable, Sendable {
    var id: Int { hour }
    let hour: Int
    let wordCount: Int
    let sessionCount: Int
    let audioDuration: TimeInterval
    let activeDayCount: Int

    init(
        hour: Int,
        wordCount: Int,
        sessionCount: Int,
        audioDuration: TimeInterval = 0,
        activeDayCount: Int = 0
    ) {
        self.hour = hour
        self.wordCount = wordCount
        self.sessionCount = sessionCount
        self.audioDuration = audioDuration
        self.activeDayCount = activeDayCount
    }

}

struct DashboardPeakHoursSummary: Codable, Equatable, Sendable {
    static let empty = DashboardPeakHoursSummary(
        startHour: 0,
        endHour: 2,
        wordCount: 0,
        sessionCount: 0,
        hourlyActivity: (0..<24).map { hour in
            DashboardHourlyActivityPoint(hour: hour, wordCount: 0, sessionCount: 0)
        }
    )

    let startHour: Int
    let endHour: Int
    let wordCount: Int
    let sessionCount: Int
    let hourlyActivity: [DashboardHourlyActivityPoint]

    var hasData: Bool {
        wordCount > 0 || sessionCount > 0
    }
}

struct DashboardStatsSummary: Codable, Equatable, Sendable {
    static let empty = DashboardStatsSummary()

    var totalCount: Int = 0
    var totalWords: Int = 0
    var totalDuration: TimeInterval = 0
    var todayCount: Int = 0
    var todayWords: Int = 0
    var todayDuration: TimeInterval = 0
    var recentSevenDayCount: Int = 0
    var recentSevenDayWords: Int = 0
    var recentSevenDayDuration: TimeInterval = 0
    var previousSevenDayCount: Int = 0
    var previousSevenDayWords: Int = 0
    var previousSevenDayDuration: TimeInterval = 0
    var lastThirtyDayCount: Int = 0
    var lastThirtyDayWords: Int = 0
    var lastThirtyDayDuration: TimeInterval = 0
    var thisYearCount: Int = 0
    var thisYearWords: Int = 0
    var thisYearDuration: TimeInterval = 0
    var todayProductivity: [DashboardProductivityPoint] = []
    var lastSevenDayProductivity: [DashboardProductivityPoint] = []
    var lastThirtyDayProductivity: [DashboardProductivityPoint] = []
    var thisYearProductivity: [DashboardProductivityPoint] = []
    var allTimeProductivity: [DashboardProductivityPoint] = []
    var thisYearDailyActivity: [DashboardProductivityPoint] = []
    var allTimeDailyActivity: [DashboardProductivityPoint] = []
    var todayModelPerformance: [ModelPerformanceSummary] = []
    var lastSevenDayModelPerformance: [ModelPerformanceSummary] = []
    var lastThirtyDayModelPerformance: [ModelPerformanceSummary] = []
    var thisYearModelPerformance: [ModelPerformanceSummary] = []
    var allTimeModelPerformance: [ModelPerformanceSummary] = []
    var todayModelUsage: ModelUsageSummary = .empty
    var lastSevenDayModelUsage: ModelUsageSummary = .empty
    var lastThirtyDayModelUsage: ModelUsageSummary = .empty
    var thisYearModelUsage: ModelUsageSummary = .empty
    var allTimeModelUsage: ModelUsageSummary = .empty
    var todayPeakHours: DashboardPeakHoursSummary = .empty
    var lastSevenDayPeakHours: DashboardPeakHoursSummary = .empty
    var lastThirtyDayPeakHours: DashboardPeakHoursSummary = .empty
    var thisYearPeakHours: DashboardPeakHoursSummary = .empty
    var allTimePeakHours: DashboardPeakHoursSummary = .empty
    /// Keyed by `DashboardInsightPeriod.rawValue`. Optional for older snapshots.
    var periodActivity: [String: DashboardPeriodActivity]? = nil
    var highlights: DashboardHighlightData? = nil
    /// First session with a known target app. Optional for older snapshots.
    var appTrackingStart: Date? = nil
}

extension DashboardStatsSummary {
    var total: DashboardMetricTotals {
        DashboardMetricTotals(count: totalCount, words: totalWords, duration: totalDuration)
    }

    var recentSevenDays: DashboardMetricTotals {
        DashboardMetricTotals(
            count: recentSevenDayCount,
            words: recentSevenDayWords,
            duration: recentSevenDayDuration
        )
    }

    var previousSevenDays: DashboardMetricTotals {
        DashboardMetricTotals(
            count: previousSevenDayCount,
            words: previousSevenDayWords,
            duration: previousSevenDayDuration
        )
    }

    func totals(for period: DashboardInsightPeriod) -> DashboardMetricTotals {
        switch period {
        case .today:
            return DashboardMetricTotals(
                count: todayCount,
                words: todayWords,
                duration: todayDuration
            )
        case .lastSevenDays:
            return recentSevenDays
        case .lastThirtyDays:
            return DashboardMetricTotals(
                count: lastThirtyDayCount,
                words: lastThirtyDayWords,
                duration: lastThirtyDayDuration
            )
        case .thisYear:
            return DashboardMetricTotals(
                count: thisYearCount,
                words: thisYearWords,
                duration: thisYearDuration
            )
        case .allTime:
            return total
        }
    }

    func productivity(for period: DashboardInsightPeriod) -> [DashboardProductivityPoint] {
        switch period {
        case .today:
            return todayProductivity
        case .lastSevenDays:
            return lastSevenDayProductivity
        case .lastThirtyDays:
            return lastThirtyDayProductivity
        case .thisYear:
            return thisYearProductivity
        case .allTime:
            return allTimeProductivity
        }
    }

    func modelPerformance(for period: DashboardInsightPeriod) -> [ModelPerformanceSummary] {
        switch period {
        case .today:
            return todayModelPerformance
        case .lastSevenDays:
            return lastSevenDayModelPerformance
        case .lastThirtyDays:
            return lastThirtyDayModelPerformance
        case .thisYear:
            return thisYearModelPerformance
        case .allTime:
            return allTimeModelPerformance
        }
    }

    func modelUsage(for period: DashboardInsightPeriod) -> ModelUsageSummary {
        switch period {
        case .today:
            return todayModelUsage
        case .lastSevenDays:
            return lastSevenDayModelUsage
        case .lastThirtyDays:
            return lastThirtyDayModelUsage
        case .thisYear:
            return thisYearModelUsage
        case .allTime:
            return allTimeModelUsage
        }
    }

    func activity(for period: DashboardInsightPeriod) -> DashboardPeriodActivity {
        periodActivity?[period.rawValue] ?? .empty
    }

    func peakHours(for period: DashboardInsightPeriod) -> DashboardPeakHoursSummary {
        switch period {
        case .today:
            return todayPeakHours
        case .lastSevenDays:
            return lastSevenDayPeakHours
        case .lastThirtyDays:
            return lastThirtyDayPeakHours
        case .thisYear:
            return thisYearPeakHours
        case .allTime:
            return allTimePeakHours
        }
    }
}

enum DashboardTimeSaving {
    static let averageTypingSpeedWordsPerMinute: Double = 40

    static func estimatedTypingTime(words: Int) -> TimeInterval {
        let estimatedTypingTimeInMinutes = Double(words) / averageTypingSpeedWordsPerMinute
        return estimatedTypingTimeInMinutes * 60
    }

    static func timeSaved(words: Int, duration: TimeInterval) -> TimeInterval {
        max(estimatedTypingTime(words: words) - duration, 0)
    }
}

enum DashboardProgressBenchmark {
    enum Equivalence {
        case matched(title: String)
        case repeated(title: String, count: Int)
        case remaining(words: Int, title: String)
    }

    private struct Milestone {
        let title: LocalizedStringResource
        let wordCount: Int

        var localizedTitle: String {
            String(localized: title)
        }
    }

    private static let repeatBenchmark = Milestone(
        title: "Tolstoy's War and Peace",
        wordCount: 700_000
    )

    private static let oneTimeMilestones = [
        Milestone(title: "The Metamorphosis", wordCount: 21_180),
        Milestone(title: "Animal Farm", wordCount: 29_966),
        Milestone(title: "The Great Gatsby", wordCount: 47_094),
        Milestone(title: "Homer's Iliad", wordCount: 114_715),
        Milestone(title: "Homer's Odyssey", wordCount: 121_365),
        Milestone(title: "Homer's Iliad and Odyssey", wordCount: 236_080),
    ]

    static func equivalence(for words: Int) -> Equivalence {
        if words >= repeatBenchmark.wordCount {
            let wholeMultiple = words / repeatBenchmark.wordCount

            if wholeMultiple >= 2 {
                return .repeated(title: repeatBenchmark.localizedTitle, count: wholeMultiple)
            }

            return .matched(title: repeatBenchmark.localizedTitle)
        }

        if let milestone = oneTimeMilestones.last(where: { words >= $0.wordCount }) {
            return .matched(title: milestone.localizedTitle)
        }

        guard let firstMilestone = oneTimeMilestones.first else {
            return .remaining(words: 0, title: "")
        }

        let remainingWords = firstMilestone.wordCount - words
        return .remaining(words: remainingWords, title: firstMilestone.localizedTitle)
    }
}

final class DashboardStatsCache: @unchecked Sendable {
    static let shared = DashboardStatsCache()

    private let lock = NSLock()
    private let snapshotStore = DashboardStatsSnapshotStore.shared
    private var summary: DashboardStatsSummary?
    private var snapshotMetadata: DashboardStatsSnapshotStore.Metadata?
    private var isStale = false
    /// Counts `markStale` calls, so a load can tell whether sessions arrived while it ran.
    private var changeCount = 0
    /// Totals from the last load, so the next one only reads newer sessions. In memory only.
    private var accumulator: DashboardStatsLoader.Accumulator?

    private init() {}

    func currentSummary() -> DashboardStatsSummary? {
        lock.lock()
        if let summary {
            lock.unlock()
            return summary
        }
        lock.unlock()

        guard let snapshot = snapshotStore.loadSnapshot() else {
            return nil
        }

        lock.lock()
        if summary == nil {
            summary = snapshot.summary
            snapshotMetadata = snapshot.metadata
            isStale = snapshotStore.isMarkedStale()
        }
        let current = summary
        lock.unlock()
        return current
    }

    func currentMetadata() -> DashboardStatsSnapshotStore.Metadata? {
        lock.lock()
        defer { lock.unlock() }
        return snapshotMetadata
    }

    /// Read before a load and pass to `update`, so sessions recorded meanwhile keep the stats stale.
    func currentChangeCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return changeCount
    }

    func currentAccumulator() -> DashboardStatsLoader.Accumulator? {
        lock.lock()
        defer { lock.unlock() }
        return accumulator
    }

    @discardableResult
    func update(
        _ summary: DashboardStatsSummary,
        accumulator: DashboardStatsLoader.Accumulator?,
        changeCountAtLoadStart: Int
    ) -> DashboardStatsSnapshotStore.Metadata {
        lock.lock()
        let changedDuringLoad = changeCount != changeCountAtLoadStart
        lock.unlock()

        let metadata = snapshotStore.saveSummary(summary, clearsStaleMark: !changedDuringLoad)

        lock.lock()
        self.summary = summary
        self.snapshotMetadata = metadata
        self.accumulator = accumulator
        self.isStale = changedDuringLoad
        lock.unlock()

        return metadata
    }

    func markStale() {
        snapshotStore.markStale()

        lock.lock()
        isStale = true
        changeCount += 1
        lock.unlock()
    }

    /// True when there are no cached stats, they're from another version, locale or day, or sessions arrived since.
    func shouldRefreshSnapshotAutomatically() -> Bool {
        lock.lock()
        let metadata = snapshotMetadata
        let isStale = isStale
        lock.unlock()

        guard let metadata else {
            return true
        }

        guard metadata.matchesCurrentEnvironment else {
            return true
        }

        if isStale || snapshotStore.isMarkedStale() {
            return true
        }

        return !metadata.wasGeneratedInCurrentDashboardDay()
    }
}

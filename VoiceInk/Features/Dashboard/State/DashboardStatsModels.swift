import Foundation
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

    var shortTitle: LocalizedStringKey {
        switch self {
        case .today: return "Today"
        case .lastSevenDays: return "7 Days"
        case .lastThirtyDays: return "30 Days"
        case .thisYear: return "This Year"
        case .allTime: return "All Time"
        }
    }
}

struct DashboardPeriodWindows: Sendable {
    let now: Date
    let calendar: Calendar
    let todayInterval: DateInterval
    let recentSevenDayInterval: DateInterval
    let recentThirtyDayInterval: DateInterval
    let thisYearInterval: DateInterval

    init(now: Date = Date(), calendar: Calendar = Self.dashboardCalendar()) {
        self.now = now
        self.calendar = calendar

        let todayStart = calendar.startOfDay(for: now)
        let recentSevenDayStart = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        let recentThirtyDayStart = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
        let thisYearStart = calendar.dateInterval(of: .year, for: now)?.start ?? now

        self.todayInterval = DateInterval(start: todayStart, end: now)
        self.recentSevenDayInterval = DateInterval(start: recentSevenDayStart, end: now)
        self.recentThirtyDayInterval = DateInterval(start: recentThirtyDayStart, end: now)
        self.thisYearInterval = DateInterval(start: thisYearStart, end: now)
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

    /// Median processing time, falling back to the average for older snapshots.
    var typicalDuration: TimeInterval? {
        typicalProcessingDuration ?? averageProcessingDuration
    }
}

/// Fixed log scale for processing times, shared by every model.
enum ModelTimeHistogram {
    static let lowerBound: TimeInterval = 0.02
    static let upperBound: TimeInterval = 3_600
    // About 13% per bin, so long waits are measured without losing detail on short ones.
    static let binCount = 96

    static func bin(for duration: TimeInterval) -> Int {
        let fraction = (log(max(duration, lowerBound)) - log(lowerBound)) / (log(upperBound) - log(lowerBound))
        return min(binCount - 1, max(0, Int(fraction * Double(binCount))))
    }

    static func center(of bin: Int) -> TimeInterval {
        seconds(atBin: Double(bin) + 0.5)
    }

    static func seconds(atBin position: Double) -> TimeInterval {
        exp(log(lowerBound) + position / Double(binCount) * (log(upperBound) - log(lowerBound)))
    }

    static func position(of duration: TimeInterval) -> Double {
        (log(max(duration, lowerBound)) - log(lowerBound)) / (log(upperBound) - log(lowerBound)) * Double(binCount)
    }

    static func median(of histogram: [Int]) -> TimeInterval? {
        let total = histogram.reduce(0, +)
        guard total > 0 else { return nil }
        let half = Double(total) / 2
        var running = 0.0
        for (bin, count) in histogram.enumerated() where count > 0 {
            if running + Double(count) >= half {
                return seconds(atBin: Double(bin) + (half - running) / Double(count))
            }
            running += Double(count)
        }
        return nil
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
    var modeSessionCounts: [String: Int]? = nil
    var pairedEnhancementCounts: [String: Int]? = nil
}

struct EnhancementTokenUsage: Codable, Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let sessionCount: Int
    let estimatedTokens: Int
    var modeSessionCounts: [String: Int]? = nil
}

struct DashboardAppUsage: Codable, Equatable, Identifiable, Sendable {
    var id: String { bundleID }
    let bundleID: String
    var name: String
    var words: Int = 0
    var sessions: Int = 0
}

struct DashboardPeriodActivity: Codable, Equatable, Sendable {
    static let empty = DashboardPeriodActivity()

    /// Usage per app bundle ID. Optional for older snapshots.
    var appUsage: [String: DashboardAppUsage]? = nil

    var sessionCount = 0
    var modeSessionCounts: [String: Int] = [:]
    /// Words per mode name. Optional for older snapshots.
    var modeWordCounts: [String: Int]? = nil
    var enhancedSessionCount = 0
    /// Sessions whose AI enhancement ran and failed, leaving the transcript as it was.
    var failedEnhancementCount = 0
    /// Wait per `ModelTimeHistogram` bin for dictations without AI. Optional for older snapshots.
    var plainWaitHistogram: [Int]? = nil
    /// The same for dictations AI enhanced (transcription plus AI time). Failed AI runs are in neither.
    var enhancedWaitHistogram: [Int]? = nil

    var allWaitHistogram: [Int] {
        let plain = plainWaitHistogram ?? []
        let enhanced = enhancedWaitHistogram ?? []
        return (0..<ModelTimeHistogram.binCount).map { bin in
            (plain.indices.contains(bin) ? plain[bin] : 0) + (enhanced.indices.contains(bin) ? enhanced[bin] : 0)
        }
    }
}

struct DashboardHighlightData: Codable, Equatable, Sendable {
    /// 53 weeks, so the activity grid can show up to a year of history.
    static let dayCount = 371

    var lastDay: Date = .distantPast
    /// Oldest first. The last element is today.
    var dailyWords: [Int] = []
    var dailySessions: [Int] = []
    var currentStreak = 0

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
}

struct DashboardPeakHoursSummary: Codable, Equatable, Sendable {
    static let empty = DashboardPeakHoursSummary(
        startHour: 0,
        endHour: 2,
        wordCount: 0,
        sessionCount: 0,
        hourlyActivity: (0..<24).map { hour in
            DashboardHourlyActivityPoint(hour: hour, wordCount: 0)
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
    var lastThirtyDayCount: Int = 0
    var lastThirtyDayWords: Int = 0
    var lastThirtyDayDuration: TimeInterval = 0
    var thisYearCount: Int = 0
    var thisYearWords: Int = 0
    var thisYearDuration: TimeInterval = 0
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
    /// Dictations from the last seven days, oldest first, capped. Optional for older snapshots.
    var recentSessions: [DashboardSessionSample]? = nil
    /// Recordings in the last seven days that failed or were cancelled. Optional for older snapshots.
    var recentFailedCount: Int? = nil
    var recentCanceledCount: Int? = nil
    /// When those failures happened, oldest first. Optional for older snapshots.
    var recentFailureDates: [Date]? = nil
    var periodRecordingOutcomes: [String: DashboardRecordingOutcomes]? = nil
}

struct DashboardRecordingOutcomes: Codable, Equatable, Sendable {
    let failed: Int
    let canceled: Int
}

struct DashboardSessionSample: Codable, Equatable, Sendable {
    static let limit = 2_000

    let timestamp: Date
    let enhancementFailed: Bool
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

/// Compares the words dictated so far with well-known books.
enum DashboardProgressBenchmark {
    enum Equivalence: Equatable {
        case none
        case matched(title: String)
        case repeated(title: String, count: Int)
    }

    private struct Milestone {
        let title: LocalizedStringResource
        let wordCount: Int
        /// Big works count up in multiples ("twice", "3 times") until the next milestone.
        var repeats = false
    }

    // Commonly cited counts; editions differ by a few percent.
    private static let milestones: [Milestone] = [
        Milestone(title: "The Little Prince", wordCount: 17_000),
        Milestone(title: "The Metamorphosis", wordCount: 21_935),
        Milestone(title: "Animal Farm", wordCount: 29_966),
        Milestone(title: "The Great Gatsby", wordCount: 47_094),
        Milestone(title: "Harry Potter and the Philosopher's Stone", wordCount: 76_944),
        Milestone(title: "The Hobbit", wordCount: 95_356),
        Milestone(title: "Pride and Prejudice", wordCount: 122_000),
        Milestone(title: "Moby-Dick", wordCount: 208_458),
        Milestone(title: "The Lord of the Rings", wordCount: 481_103),
        Milestone(title: "War and Peace", wordCount: 587_287),
        Milestone(title: "Shakespeare's complete works", wordCount: 884_647),
        Milestone(title: "the whole Harry Potter series", wordCount: 1_084_170),
        Milestone(title: "In Search of Lost Time", wordCount: 1_200_000),
        Milestone(title: "the Game of Thrones books", wordCount: 1_770_000, repeats: true),
        Milestone(title: "the Encyclopaedia Britannica", wordCount: 44_000_000),
        Milestone(title: "the Oxford English Dictionary", wordCount: 59_000_000, repeats: true),
    ]

    static func equivalence(for words: Int) -> Equivalence {
        guard let milestone = milestones.last(where: { words >= $0.wordCount }) else { return .none }
        let title = String(localized: milestone.title)
        let count = words / milestone.wordCount
        return milestone.repeats && count >= 2 ? .repeated(title: title, count: count) : .matched(title: title)
    }

    /// The line under the hero headline, such as "Dictated 120K words, equivalent to The Hobbit."
    static func text(for totalWords: Int) -> String {
        let count = Formatters.formattedCompactNumber(totalWords)
        let unit = totalWords == 1 ? String(localized: "word") : String(localized: "words")
        let words = String(localized: "\(count) \(unit)")

        switch equivalence(for: totalWords) {
        case .none:
            return String(localized: "Dictated \(words).")
        case .matched(let title):
            return String(localized: "Dictated \(words), equivalent to \(title).")
        case .repeated(let title, let count):
            let multiple = count == 2
                ? String(localized: "twice")
                : String(localized: "\(Formatters.formattedNumber(count)) times")
            return String(localized: "Dictated \(words), equivalent to \(title) \(multiple).")
        }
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
    /// Bumped when existing sessions are edited, so totals from an older load are never kept.
    private var totalsGeneration = 0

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

    /// Read before a load and pass to `update`, so sessions recorded meanwhile keep the stats stale.
    func currentChangeCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return changeCount
    }

    func currentAccumulator() -> (accumulator: DashboardStatsLoader.Accumulator?, generation: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (accumulator, totalsGeneration)
    }

    @discardableResult
    func update(
        _ summary: DashboardStatsSummary,
        accumulator: DashboardStatsLoader.Accumulator?,
        changeCountAtLoadStart: Int,
        generationAtLoadStart: Int
    ) -> DashboardStatsSnapshotStore.Metadata {
        lock.lock()
        let changedDuringLoad = changeCount != changeCountAtLoadStart
        lock.unlock()

        let metadata = snapshotStore.saveSummary(summary, clearsStaleMark: !changedDuringLoad)

        lock.lock()
        self.summary = summary
        self.snapshotMetadata = metadata
        self.accumulator = totalsGeneration == generationAtLoadStart ? accumulator : nil
        self.isStale = changedDuringLoad
        lock.unlock()

        return metadata
    }

    /// Call after any save that changes the stats, even when no dashboard is open.
    /// Pass `discardingTotals` when existing sessions were edited, so the next load rebuilds.
    static func statsDidChange(discardingTotals: Bool = false) {
        if discardingTotals {
            shared.discardTotals()
        }
        shared.markStale()
        NotificationCenter.default.post(name: .sessionMetricsDidChange, object: nil)
    }

    private func discardTotals() {
        lock.lock()
        accumulator = nil
        totalsGeneration += 1
        lock.unlock()
    }

    func markStale() {
        snapshotStore.markStale()

        lock.lock()
        isStale = true
        changeCount += 1
        lock.unlock()
    }

    /// True when stats are missing, stale, or from another version, locale or day.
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

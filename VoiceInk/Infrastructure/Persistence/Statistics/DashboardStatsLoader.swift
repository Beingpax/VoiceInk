import Foundation
import SwiftData

enum DashboardStatsLoader {
    static func load(from modelContainer: ModelContainer) async throws -> DashboardStatsSummary {
        try await load(from: modelContainer, reusing: nil).summary
    }

    /// Builds the Insights summary, adding only new sessions to `previous` when it's still valid
    /// (same hour, locale and time zone), otherwise rebuilding. Returns totals for the next refresh.
    static func load(
        from modelContainer: ModelContainer,
        reusing previous: Accumulator?
    ) async throws -> (summary: DashboardStatsSummary, accumulator: Accumulator) {
        // Background priority yields to the UI and transcription.
        let task = Task.detached(priority: .background) { () throws -> (DashboardStatsSummary, Accumulator) in
            try Task.checkCancellation()

            let context = ModelContext(modelContainer)
            let count = try context.fetchCount(FetchDescriptor<SessionMetric>())

            if var accumulator = previous, accumulator.isReusable(at: Date()), let last = accumulator.lastTimestamp {
                let newer = try context.fetchCount(
                    FetchDescriptor<SessionMetric>(predicate: #Predicate { $0.timestamp > last })
                )
                if accumulator.rowCount + newer == count {
                    try ingest(into: &accumulator, after: last, from: modelContainer)
                    if accumulator.rowCount == count {
                        return (withRecordingOutcomes(accumulator.makeSummary(), context: context), accumulator)
                    }
                }
            }

            var accumulator = Accumulator()
            try ingest(into: &accumulator, after: nil, from: modelContainer)
            try Task.checkCancellation()
            return (withRecordingOutcomes(accumulator.makeSummary(), context: context), accumulator)
        }

        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Adds the last seven days' failed and cancelled recordings. They have no session metric,
    /// so they're counted from the transcripts.
    private static func withRecordingOutcomes(
        _ summary: DashboardStatsSummary,
        context: ModelContext
    ) -> DashboardStatsSummary {
        var summary = summary
        let start = DashboardPeriodWindows().recentSevenDayInterval.start
        let failed = TranscriptionStatus.failed.rawValue
        let canceled = TranscriptionStatus.canceled.rawValue
        var failures = FetchDescriptor<Transcription>(
            predicate: #Predicate { $0.timestamp >= start && $0.transcriptionStatus == failed },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        failures.propertiesToFetch = [\.timestamp]
        failures.fetchLimit = DashboardSessionSample.limit
        let failureDates = (try? context.fetch(failures))?.map(\.timestamp)
        summary.recentFailureDates = failureDates
        summary.recentFailedCount = try? context.fetchCount(
            FetchDescriptor<Transcription>(
                predicate: #Predicate { $0.timestamp >= start && $0.transcriptionStatus == failed }
            )
        )
        summary.recentCanceledCount = try? context.fetchCount(
            FetchDescriptor<Transcription>(
                predicate: #Predicate { $0.timestamp >= start && $0.transcriptionStatus == canceled }
            )
        )
        return summary
    }

    /// Reads sessions newer than `after` (all when nil) in time order, in batches, and adds them.
    private static func ingest(into accumulator: inout Accumulator, after: Date?, from modelContainer: ModelContainer) throws {
        let batchSize = 5_000
        let predicate: Predicate<SessionMetric>? = after.map { last in #Predicate { $0.timestamp > last } }
        var offset = 0

        while true {
            try Task.checkCancellation()

            var descriptor = FetchDescriptor<SessionMetric>(
                predicate: predicate,
                sortBy: [SortDescriptor(\SessionMetric.timestamp, order: .forward)]
            )
            descriptor.fetchLimit = batchSize
            descriptor.fetchOffset = offset
            // Only the columns `MetricRow` reads.
            descriptor.propertiesToFetch = [
                \.timestamp, \.wordCount, \.audioDuration, \.transcriptionModelName, \.transcriptionDuration,
                \.modeName, \.aiEnhancementModelName, \.enhancementDuration, \.enhancementEstimatedTokenCount,
                \.targetAppBundleID, \.targetAppName,
            ]

            // One context per batch, so records are released between batches.
            let batchContext = ModelContext(modelContainer)
            // Keep the context alive until the batch is processed.
            defer { withExtendedLifetime(batchContext) {} }
            let records = try batchContext.fetch(descriptor)
            for metric in records {
                // Read each record once; everything else works on plain values.
                accumulator.add(MetricRow(metric))
            }

            if records.count < batchSize {
                break
            }
            offset += records.count
        }
    }

    /// The day or hour containing `date`, half-open so midnight belongs to the new day.
    fileprivate static func boundary(of component: Calendar.Component, for date: Date, calendar: Calendar) -> HalfOpenInterval {
        guard let interval = calendar.dateInterval(of: component, for: date) else {
            return HalfOpenInterval(start: date, end: date)
        }
        return HalfOpenInterval(start: interval.start, end: interval.end)
    }

    /// The bundle ID of the app a session was pasted into, if it was recorded.
    fileprivate static func targetAppID(of metric: MetricRow) -> String? {
        metric.targetAppBundleID
    }

    /// Current streak, counted from yesterday when today has no sessions yet.
    private static func streaks(activeDays: Set<Date>, today: Date, calendar: Calendar) -> (current: Int, longest: Int) {
        guard !activeDays.isEmpty else { return (0, 0) }

        var current = 0
        var cursor = activeDays.contains(today) ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        while activeDays.contains(cursor) {
            current += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = calendar.startOfDay(for: previous)
        }

        var longest = 0
        var run = 0
        var previousDay: Date?
        for day in activeDays.sorted() {
            if let previousDay,
                let expected = calendar.date(byAdding: .day, value: 1, to: previousDay),
                calendar.isDate(expected, inSameDayAs: day)
            {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previousDay = day
        }

        return (current, max(longest, current))
    }

    private static func monthlyProductivityPoints(
        from startDate: Date,
        through endDate: Date,
        calendar: Calendar,
        wordsByMonth: [Date: Int] = [:]
    ) -> [DashboardProductivityPoint] {
        let startMonth = startOfMonth(for: startDate, calendar: calendar)
        let endMonth = startOfMonth(for: endDate, calendar: calendar)
        guard let monthCount = calendar.dateComponents([.month], from: startMonth, to: endMonth).month else {
            return []
        }

        let labelFormatter = DateFormatter()
        labelFormatter.calendar = calendar
        labelFormatter.locale = .current
        labelFormatter.dateFormat = "MMM"

        let accessibilityFormatter = DateFormatter()
        accessibilityFormatter.calendar = calendar
        accessibilityFormatter.locale = .current
        accessibilityFormatter.dateFormat = "MMMM yyyy"

        return (0...max(monthCount, 0)).compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: offset, to: startMonth) else {
                return nil
            }

            return DashboardProductivityPoint(
                date: startOfMonth(for: date, calendar: calendar),
                label: labelFormatter.string(from: date),
                accessibilityLabel: accessibilityFormatter.string(from: date),
                words: wordsByMonth[startOfMonth(for: date, calendar: calendar), default: 0]
            )
        }
    }

    private static func dailyProductivityPoints(
        from startDate: Date,
        through endDate: Date,
        calendar: Calendar,
        wordsByDay: [Date: Int] = [:]
    ) -> [DashboardProductivityPoint] {
        let firstDay = calendar.startOfDay(for: startDate)
        let lastDay = calendar.startOfDay(for: endDate)
        guard let dayCount = calendar.dateComponents([.day], from: firstDay, to: lastDay).day else {
            return []
        }

        let labelFormatter = DateFormatter()
        labelFormatter.calendar = calendar
        labelFormatter.locale = .current
        labelFormatter.setLocalizedDateFormatFromTemplate("MMM d")

        let accessibilityFormatter = DateFormatter()
        accessibilityFormatter.calendar = calendar
        accessibilityFormatter.locale = .current
        accessibilityFormatter.dateStyle = .full

        return (0...max(dayCount, 0)).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: firstDay) else {
                return nil
            }

            let day = calendar.startOfDay(for: date)
            return DashboardProductivityPoint(
                date: day,
                label: labelFormatter.string(from: day),
                accessibilityLabel: accessibilityFormatter.string(from: day),
                words: wordsByDay[day, default: 0]
            )
        }
    }

    private static func hourlyProductivityPoints(
        now: Date,
        calendar: Calendar
    ) -> [DashboardProductivityPoint] {
        let todayStart = calendar.startOfDay(for: now)
        let labelFormatter = Formatters.localizedHourFormatter(calendar: calendar)
        let accessibilityFormatter = Formatters.localizedHourFormatter(calendar: calendar)

        return (0..<24).compactMap { offset in
            guard let date = calendar.date(byAdding: .hour, value: offset, to: todayStart) else {
                return nil
            }

            return DashboardProductivityPoint(
                date: startOfHour(for: date, calendar: calendar),
                label: labelFormatter.string(from: date),
                accessibilityLabel: accessibilityFormatter.string(from: date)
            )
        }
    }

    private static func productivityPoints(
        dayCount: Int,
        now: Date,
        calendar: Calendar,
        labelStyle: DashboardProductivityLabelStyle
    ) -> [DashboardProductivityPoint] {
        guard let startDate = calendar.date(byAdding: .day, value: -(dayCount - 1), to: calendar.startOfDay(for: now))
        else {
            return []
        }

        let labelFormatter = DateFormatter()
        labelFormatter.calendar = calendar
        labelFormatter.locale = .current
        labelFormatter.dateFormat = labelStyle.dateFormat

        let accessibilityFormatter = DateFormatter()
        accessibilityFormatter.calendar = calendar
        accessibilityFormatter.locale = .current
        accessibilityFormatter.dateStyle = .medium

        return (0..<dayCount).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: startDate) else {
                return nil
            }

            return DashboardProductivityPoint(
                date: calendar.startOfDay(for: date),
                label: labelFormatter.string(from: date),
                accessibilityLabel: accessibilityFormatter.string(from: date)
            )
        }
    }

    private static func modelPerformance(
        transcription: [String: ModelPerformanceAccumulator],
        enhancement: [String: ModelPerformanceAccumulator]
    ) -> [ModelPerformanceSummary] {
        let transcriptionSummaries = transcription.map { name, accumulator in
            accumulator.summary(kind: .transcription, name: name)
        }
        let enhancementSummaries = enhancement.map { name, accumulator in
            accumulator.summary(kind: .enhancement, name: name)
        }

        return transcriptionSummaries.sortedForPerformanceDisplay() + enhancementSummaries.sortedForPerformanceDisplay()
    }

    private static func addModelPerformance(
        for metric: MetricRow,
        transcriptionPerformance: inout [String: ModelPerformanceAccumulator],
        enhancementPerformance: inout [String: ModelPerformanceAccumulator]
    ) {
        if let modelName = metric.transcriptionModelName,
            let transcriptionDuration = metric.transcriptionDuration,
            transcriptionDuration > 0
        {
            transcriptionPerformance[modelName, default: ModelPerformanceAccumulator()].add(
                processingDuration: transcriptionDuration,
                audioDuration: metric.audioDuration
            )
        }

        if let modelName = metric.aiEnhancementModelName,
            let enhancementDuration = metric.enhancementDuration,
            enhancementDuration > 0
        {
            enhancementPerformance[modelName, default: ModelPerformanceAccumulator()].add(
                processingDuration: enhancementDuration
            )
        }
    }

    private static func modelUsage(
        transcriptionAudio: [String: TranscriptionAudioUsageAccumulator],
        enhancementTokens: [String: EnhancementTokenUsageAccumulator]
    ) -> ModelUsageSummary {
        let transcriptionSummaries =
            transcriptionAudio
            .map { name, accumulator in accumulator.summary(name: name) }
            .sorted { lhs, rhs in
                if lhs.totalAudioDuration != rhs.totalAudioDuration {
                    return lhs.totalAudioDuration > rhs.totalAudioDuration
                }

                if lhs.sessionCount != rhs.sessionCount {
                    return lhs.sessionCount > rhs.sessionCount
                }

                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

        let enhancementSummaries =
            enhancementTokens
            .map { name, accumulator in accumulator.summary(name: name) }
            .sorted { lhs, rhs in
                if lhs.estimatedTokens != rhs.estimatedTokens {
                    return lhs.estimatedTokens > rhs.estimatedTokens
                }

                if lhs.sessionCount != rhs.sessionCount {
                    return lhs.sessionCount > rhs.sessionCount
                }

                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

        return ModelUsageSummary(
            transcriptionModels: transcriptionSummaries,
            enhancementModels: enhancementSummaries
        )
    }

    private static func addModelUsage(
        for metric: MetricRow,
        transcriptionAudioUsage: inout [String: TranscriptionAudioUsageAccumulator],
        enhancementTokenUsage: inout [String: EnhancementTokenUsageAccumulator]
    ) {
        let modeName = metric.modeName
        let enhancementModelName = metric.aiEnhancementModelName

        if let modelName = metric.transcriptionModelName,
            metric.audioDuration > 0
        {
            transcriptionAudioUsage[modelName, default: TranscriptionAudioUsageAccumulator()].add(
                audioDuration: metric.audioDuration,
                words: metric.wordCount,
                modeName: modeName,
                enhancementModelName: enhancementModelName
            )
        }

        if let modelName = enhancementModelName {
            let tokens = max(metric.enhancementEstimatedTokenCount ?? 0, 0)
            enhancementTokenUsage[modelName, default: EnhancementTokenUsageAccumulator()].add(
                tokens: tokens,
                modeName: modeName
            )
        }
    }

    private static func addPeakHour(
        for metric: MetricRow,
        hour: Int,
        day: Date,
        to peakHours: inout [Int: DashboardPeakHourAccumulator]
    ) {
        peakHours[hour, default: DashboardPeakHourAccumulator()].add(
            words: metric.wordCount,
            audioDuration: metric.audioDuration,
            day: day
        )
    }

    private static func peakHoursSummary(from peakHours: [Int: DashboardPeakHourAccumulator])
        -> DashboardPeakHoursSummary
    {
        let hourlyActivity = (0..<24).map { hour in
            peakHours[hour, default: DashboardPeakHourAccumulator()].point(hour: hour)
        }

        var bestStartHour = 0
        var bestWordCount = 0
        var bestSessionCount = 0

        for startHour in 0..<24 {
            let first = peakHours[startHour, default: DashboardPeakHourAccumulator()]
            let second = peakHours[(startHour + 1) % 24, default: DashboardPeakHourAccumulator()]
            let windowWordCount = first.wordCount + second.wordCount
            let windowSessionCount = first.sessionCount + second.sessionCount

            if windowWordCount > bestWordCount
                || (windowWordCount == bestWordCount && windowSessionCount > bestSessionCount)
            {
                bestStartHour = startHour
                bestWordCount = windowWordCount
                bestSessionCount = windowSessionCount
            }
        }

        return DashboardPeakHoursSummary(
            startHour: bestStartHour,
            endHour: (bestStartHour + 2) % 24,
            wordCount: bestWordCount,
            sessionCount: bestSessionCount,
            hourlyActivity: hourlyActivity
        )
    }
}

private func startOfMonth(for date: Date, calendar: Calendar) -> Date {
    calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
}

private func startOfHour(for date: Date, calendar: Calendar) -> Date {
    calendar.dateInterval(of: .hour, for: date)?.start ?? date
}

private enum DashboardProductivityLabelStyle {
    case weekday
    case dayOfMonth

    var dateFormat: String {
        switch self {
        case .weekday: return "E"
        case .dayOfMonth: return "d"
        }
    }
}

private struct ModelPerformanceAccumulator {
    var sessionCount = 0
    var totalProcessingDuration: TimeInterval = 0
    var totalAudioDuration: TimeInterval = 0
    var processingDurations: [TimeInterval] = []

    mutating func add(processingDuration: TimeInterval, audioDuration: TimeInterval = 0) {
        sessionCount += 1
        totalProcessingDuration += processingDuration
        totalAudioDuration += max(audioDuration, 0)
        processingDurations.append(processingDuration)
    }

    func summary(kind: ModelInsightKind, name: String) -> ModelPerformanceSummary {
        let sorted = processingDurations.sorted()
        var histogram = Array(repeating: 0, count: ModelTimeHistogram.binCount)
        for duration in processingDurations where duration > 0 {
            histogram[ModelTimeHistogram.bin(for: duration)] += 1
        }
        return ModelPerformanceSummary(
            kind: kind,
            name: name,
            sessionCount: sessionCount,
            averageProcessingDuration: sessionCount > 0 ? totalProcessingDuration / Double(sessionCount) : nil,
            averageSpeedFactor: totalProcessingDuration > 0 && totalAudioDuration > 0
                ? totalAudioDuration / totalProcessingDuration : nil,
            fastProcessingDuration: percentile(sorted, 0.1),
            typicalProcessingDuration: percentile(sorted, 0.5),
            slowProcessingDuration: percentile(sorted, 0.9),
            processingHistogram: sorted.isEmpty ? nil : histogram
        )
    }
}

/// Nearest-rank percentile of an already sorted array.
private func percentile(_ sorted: [TimeInterval], _ fraction: Double) -> TimeInterval? {
    guard !sorted.isEmpty else { return nil }
    let index = Int((Double(sorted.count - 1) * fraction).rounded())
    return sorted[min(max(index, 0), sorted.count - 1)]
}

private struct TranscriptionAudioUsageAccumulator {
    var sessionCount = 0
    var totalAudioDuration: TimeInterval = 0
    var wordCount = 0
    var modeSessionCounts: [String: Int] = [:]
    var pairedEnhancementCounts: [String: Int] = [:]

    mutating func add(audioDuration: TimeInterval, words: Int, modeName: String?, enhancementModelName: String?) {
        sessionCount += 1
        totalAudioDuration += audioDuration
        wordCount += max(words, 0)
        if let modeName {
            modeSessionCounts[modeName, default: 0] += 1
        }
        if let enhancementModelName {
            pairedEnhancementCounts[enhancementModelName, default: 0] += 1
        }
    }

    func summary(name: String) -> TranscriptionModelUsage {
        TranscriptionModelUsage(
            name: name,
            sessionCount: sessionCount,
            totalAudioDuration: totalAudioDuration,
            wordCount: wordCount,
            modeSessionCounts: modeSessionCounts,
            pairedEnhancementCounts: pairedEnhancementCounts
        )
    }
}

private struct EnhancementTokenUsageAccumulator {
    var sessionCount = 0
    var estimatedTokens = 0
    var modeSessionCounts: [String: Int] = [:]

    mutating func add(tokens: Int, modeName: String?) {
        sessionCount += 1
        estimatedTokens += tokens
        if let modeName {
            modeSessionCounts[modeName, default: 0] += 1
        }
    }

    func summary(name: String) -> EnhancementTokenUsage {
        EnhancementTokenUsage(
            name: name,
            sessionCount: sessionCount,
            estimatedTokens: estimatedTokens,
            modeSessionCounts: modeSessionCounts
        )
    }
}

private extension DashboardPeriodActivity {
    mutating func add(_ metric: MetricRow) {
        sessionCount += 1

        if let appID = DashboardStatsLoader.targetAppID(of: metric) {
            if appUsage == nil {
                appUsage = [:]
            }
            // Mutate in place so the dictionary isn't copied for every record.
            appUsage?[appID, default: DashboardAppUsage(bundleID: appID, name: appID)].words += metric.wordCount
            appUsage?[appID]?.sessions += 1
            if let name = metric.targetAppName {
                appUsage?[appID]?.name = name
            }
        }

        if let modeName = metric.modeName {
            modeSessionCounts[modeName, default: 0] += 1
            if modeWordCounts == nil {
                modeWordCounts = [:]
            }
            modeWordCounts?[modeName, default: 0] += metric.wordCount
        } else {
            unassignedModeSessionCount += 1
        }

        if metric.aiEnhancementModelName != nil {
            if metric.enhancementFailed {
                failedEnhancementCount += 1
            } else {
                enhancedSessionCount += 1
            }
        }

        if let transcriptionDuration = metric.transcriptionDuration, transcriptionDuration > 0 {
            timedTranscriptionCount += 1
            transcriptionDurationTotal += transcriptionDuration
        }

        // Every enhanced dictation with a timing, whether or not its transcription was timed.
        if let enhancementDuration = metric.enhancementDuration, enhancementDuration > 0 {
            timedEnhancementCount += 1
            enhancementDurationTotal += enhancementDuration
        }
    }
}

private struct DashboardPeakHourAccumulator {
    var wordCount = 0
    var sessionCount = 0
    var audioDuration: TimeInterval = 0
    var activeDays: Set<Date> = []

    mutating func add(words: Int, audioDuration: TimeInterval, day: Date) {
        wordCount += words
        sessionCount += 1
        self.audioDuration += audioDuration
        activeDays.insert(day)
    }

    func point(hour: Int) -> DashboardHourlyActivityPoint {
        DashboardHourlyActivityPoint(
            hour: hour,
            wordCount: wordCount,
            sessionCount: sessionCount,
            audioDuration: audioDuration,
            activeDayCount: activeDays.count
        )
    }
}

extension DashboardStatsLoader {
    /// Running totals behind the summary. A value type, so a cancelled refresh leaves the saved copy intact.
    struct Accumulator: @unchecked Sendable {
        /// Valid until the end of the hour they were started in.
        let validUntil: Date
        let localeIdentifier: String
        private(set) var rowCount = 0
        private(set) var lastTimestamp: Date?

        fileprivate var words: Int
        fileprivate var duration: TimeInterval
        fileprivate var todayCount: Int
        fileprivate var todayWords: Int
        fileprivate var todayDuration: TimeInterval
        fileprivate var recentSevenDayCount: Int
        fileprivate var recentSevenDayWords: Int
        fileprivate var recentSevenDayDuration: TimeInterval
        fileprivate var previousSevenDayCount: Int
        fileprivate var previousSevenDayWords: Int
        fileprivate var previousSevenDayDuration: TimeInterval
        fileprivate var lastThirtyDayCount: Int
        fileprivate var lastThirtyDayWords: Int
        fileprivate var lastThirtyDayDuration: TimeInterval
        fileprivate var thisYearCount: Int
        fileprivate var thisYearWords: Int
        fileprivate var thisYearDuration: TimeInterval
        fileprivate var lastSevenDayTranscriptionPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var lastSevenDayEnhancementPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var lastThirtyDayTranscriptionPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var lastThirtyDayEnhancementPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var thisYearTranscriptionPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var thisYearEnhancementPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var allTimeTranscriptionPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var allTimeEnhancementPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var todayTranscriptionPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var todayEnhancementPerformance: [String: ModelPerformanceAccumulator]
        fileprivate var lastSevenDayTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator]
        fileprivate var lastSevenDayEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator]
        fileprivate var lastThirtyDayTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator]
        fileprivate var lastThirtyDayEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator]
        fileprivate var thisYearTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator]
        fileprivate var thisYearEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator]
        fileprivate var allTimeTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator]
        fileprivate var allTimeEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator]
        fileprivate var todayTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator]
        fileprivate var todayEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator]
        fileprivate var todayPeakHours: [Int: DashboardPeakHourAccumulator]
        fileprivate var lastSevenDayPeakHours: [Int: DashboardPeakHourAccumulator]
        fileprivate var lastThirtyDayPeakHours: [Int: DashboardPeakHourAccumulator]
        fileprivate var thisYearPeakHours: [Int: DashboardPeakHourAccumulator]
        fileprivate var allTimePeakHours: [Int: DashboardPeakHourAccumulator]
        fileprivate var allTimeMonthWords: [Date: Int]
        fileprivate var allTimeDayWords: [Date: Int]
        fileprivate var firstMetricDate: Date?
        fileprivate var windows: DashboardPeriodWindows
        fileprivate var now: Date
        fileprivate var calendar: Calendar
        fileprivate var todayProductivity: [DashboardProductivityPoint]
        fileprivate var lastSevenDayProductivity: [DashboardProductivityPoint]
        fileprivate var lastThirtyDayProductivity: [DashboardProductivityPoint]
        fileprivate var thisYearProductivity: [DashboardProductivityPoint]
        fileprivate var thisYearDailyActivity: [DashboardProductivityPoint]
        fileprivate var todayHourIndices: [Date: Int]
        fileprivate var sevenDayIndices: [Date: Int]
        fileprivate var thirtyDayIndices: [Date: Int]
        fileprivate var thisYearMonthIndices: [Date: Int]
        fileprivate var thisYearDayIndices: [Date: Int]
        fileprivate var todayActivity: DashboardPeriodActivity
        fileprivate var lastSevenDayActivity: DashboardPeriodActivity
        fileprivate var lastThirtyDayActivity: DashboardPeriodActivity
        fileprivate var thisYearActivity: DashboardPeriodActivity
        fileprivate var allTimeActivity: DashboardPeriodActivity
        fileprivate var recentSessions: [DashboardSessionSample]
        fileprivate var highlightDayCount: Int
        fileprivate var todayStart: Date
        fileprivate var highlightStart: Date
        fileprivate var highlightDayIndices: [Date: Int]
        fileprivate var highlightWords: [Int]
        fileprivate var highlightSessions: [Int]
        fileprivate var highlightAudio: [TimeInterval]
        fileprivate var previousSevenDayAppWords: [String: Int]
        fileprivate var previousThirtyDayAppWords: [String: Int]
        fileprivate var appTrackingStart: Date?
        fileprivate var dayCache: HalfOpenInterval
        fileprivate var hourCache: HalfOpenInterval
        fileprivate var cachedMonthStart: Date
        fileprivate var cachedHour: Int
        fileprivate var dayIndices: DayIndices

        init(startedAt date: Date = Date()) {
            // Lay windows out to the end of this hour so later sessions still fit.
            let hourCalendar = DashboardPeriodWindows.dashboardCalendar()
            let hourEnd = hourCalendar.dateInterval(of: .hour, for: date)?.end ?? date
            let effectiveNow = max(date, hourEnd.addingTimeInterval(-0.001))
            validUntil = hourEnd
            localeIdentifier = Locale.current.identifier

            var words = 0
            var duration: TimeInterval = 0
            var todayCount = 0
            var todayWords = 0
            var todayDuration: TimeInterval = 0
            var recentSevenDayCount = 0
            var recentSevenDayWords = 0
            var recentSevenDayDuration: TimeInterval = 0
            var previousSevenDayCount = 0
            var previousSevenDayWords = 0
            var previousSevenDayDuration: TimeInterval = 0
            var lastThirtyDayCount = 0
            var lastThirtyDayWords = 0
            var lastThirtyDayDuration: TimeInterval = 0
            var thisYearCount = 0
            var thisYearWords = 0
            var thisYearDuration: TimeInterval = 0
            var lastSevenDayTranscriptionPerformance: [String: ModelPerformanceAccumulator] = [:]
            var lastSevenDayEnhancementPerformance: [String: ModelPerformanceAccumulator] = [:]
            var lastThirtyDayTranscriptionPerformance: [String: ModelPerformanceAccumulator] = [:]
            var lastThirtyDayEnhancementPerformance: [String: ModelPerformanceAccumulator] = [:]
            var thisYearTranscriptionPerformance: [String: ModelPerformanceAccumulator] = [:]
            var thisYearEnhancementPerformance: [String: ModelPerformanceAccumulator] = [:]
            var allTimeTranscriptionPerformance: [String: ModelPerformanceAccumulator] = [:]
            var allTimeEnhancementPerformance: [String: ModelPerformanceAccumulator] = [:]
            var todayTranscriptionPerformance: [String: ModelPerformanceAccumulator] = [:]
            var todayEnhancementPerformance: [String: ModelPerformanceAccumulator] = [:]
            var lastSevenDayTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator] = [:]
            var lastSevenDayEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator] = [:]
            var lastThirtyDayTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator] = [:]
            var lastThirtyDayEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator] = [:]
            var thisYearTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator] = [:]
            var thisYearEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator] = [:]
            var allTimeTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator] = [:]
            var allTimeEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator] = [:]
            var todayTranscriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator] = [:]
            var todayEnhancementTokenUsage: [String: EnhancementTokenUsageAccumulator] = [:]
            var todayPeakHours: [Int: DashboardPeakHourAccumulator] = [:]
            var lastSevenDayPeakHours: [Int: DashboardPeakHourAccumulator] = [:]
            var lastThirtyDayPeakHours: [Int: DashboardPeakHourAccumulator] = [:]
            var thisYearPeakHours: [Int: DashboardPeakHourAccumulator] = [:]
            var allTimePeakHours: [Int: DashboardPeakHourAccumulator] = [:]
            var allTimeMonthWords: [Date: Int] = [:]
            var allTimeDayWords: [Date: Int] = [:]
            var firstMetricDate: Date?
            let windows = DashboardPeriodWindows(now: effectiveNow)
            let now = windows.now
            let calendar = windows.calendar
            var todayProductivity = DashboardStatsLoader.hourlyProductivityPoints(now: now, calendar: calendar)
            var lastSevenDayProductivity = DashboardStatsLoader.productivityPoints(
                dayCount: 7, now: now, calendar: calendar, labelStyle: .weekday)
            var lastThirtyDayProductivity = DashboardStatsLoader.productivityPoints(
                dayCount: 30, now: now, calendar: calendar, labelStyle: .dayOfMonth)
            var thisYearProductivity = DashboardStatsLoader.monthlyProductivityPoints(
                from: windows.thisYearStart, through: now, calendar: calendar)
            var thisYearDailyActivity = DashboardStatsLoader.dailyProductivityPoints(
                from: windows.thisYearStart, through: now, calendar: calendar)
            let todayHourIndices = Dictionary(
                uniqueKeysWithValues: todayProductivity.enumerated().map { index, point in
                    (startOfHour(for: point.date, calendar: calendar), index)
                })
            let sevenDayIndices = Dictionary(
                uniqueKeysWithValues: lastSevenDayProductivity.enumerated().map { index, point in
                    (calendar.startOfDay(for: point.date), index)
                })
            let thirtyDayIndices = Dictionary(
                uniqueKeysWithValues: lastThirtyDayProductivity.enumerated().map { index, point in
                    (calendar.startOfDay(for: point.date), index)
                })
            let thisYearMonthIndices = Dictionary(
                uniqueKeysWithValues: thisYearProductivity.enumerated().map { index, point in
                    (startOfMonth(for: point.date, calendar: calendar), index)
                })
            let thisYearDayIndices = Dictionary(
                uniqueKeysWithValues: thisYearDailyActivity.enumerated().map { index, point in
                    (calendar.startOfDay(for: point.date), index)
                })
            var todayActivity = DashboardPeriodActivity()
            var lastSevenDayActivity = DashboardPeriodActivity()
            var lastThirtyDayActivity = DashboardPeriodActivity()
            var thisYearActivity = DashboardPeriodActivity()
            var allTimeActivity = DashboardPeriodActivity()
            let highlightDayCount = DashboardHighlightData.dayCount
            let todayStart = calendar.startOfDay(for: now)
            let highlightStart =
                calendar.date(byAdding: .day, value: -(highlightDayCount - 1), to: todayStart) ?? todayStart
            let highlightDayIndices = Dictionary(
                (0..<highlightDayCount).compactMap { offset -> (Date, Int)? in
                    guard let date = calendar.date(byAdding: .day, value: offset, to: highlightStart) else {
                        return nil
                    }
                    return (calendar.startOfDay(for: date), offset)
                },
                uniquingKeysWith: { first, _ in first }
            )
            var highlightWords = Array(repeating: 0, count: highlightDayCount)
            var highlightSessions = Array(repeating: 0, count: highlightDayCount)
            var highlightAudio = Array(repeating: TimeInterval(0), count: highlightDayCount)
            var previousSevenDayAppWords: [String: Int] = [:]
            var previousThirtyDayAppWords: [String: Int] = [:]
            var appTrackingStart: Date?
            var dayCache = HalfOpenInterval.empty
            var hourCache = HalfOpenInterval.empty
            var cachedMonthStart = Date.distantPast
            var cachedHour = 0
            var dayIndices = DayIndices()

            self.words = words
            self.duration = duration
            self.todayCount = todayCount
            self.todayWords = todayWords
            self.todayDuration = todayDuration
            self.recentSevenDayCount = recentSevenDayCount
            self.recentSevenDayWords = recentSevenDayWords
            self.recentSevenDayDuration = recentSevenDayDuration
            self.previousSevenDayCount = previousSevenDayCount
            self.previousSevenDayWords = previousSevenDayWords
            self.previousSevenDayDuration = previousSevenDayDuration
            self.lastThirtyDayCount = lastThirtyDayCount
            self.lastThirtyDayWords = lastThirtyDayWords
            self.lastThirtyDayDuration = lastThirtyDayDuration
            self.thisYearCount = thisYearCount
            self.thisYearWords = thisYearWords
            self.thisYearDuration = thisYearDuration
            self.lastSevenDayTranscriptionPerformance = lastSevenDayTranscriptionPerformance
            self.lastSevenDayEnhancementPerformance = lastSevenDayEnhancementPerformance
            self.lastThirtyDayTranscriptionPerformance = lastThirtyDayTranscriptionPerformance
            self.lastThirtyDayEnhancementPerformance = lastThirtyDayEnhancementPerformance
            self.thisYearTranscriptionPerformance = thisYearTranscriptionPerformance
            self.thisYearEnhancementPerformance = thisYearEnhancementPerformance
            self.allTimeTranscriptionPerformance = allTimeTranscriptionPerformance
            self.allTimeEnhancementPerformance = allTimeEnhancementPerformance
            self.todayTranscriptionPerformance = todayTranscriptionPerformance
            self.todayEnhancementPerformance = todayEnhancementPerformance
            self.lastSevenDayTranscriptionAudioUsage = lastSevenDayTranscriptionAudioUsage
            self.lastSevenDayEnhancementTokenUsage = lastSevenDayEnhancementTokenUsage
            self.lastThirtyDayTranscriptionAudioUsage = lastThirtyDayTranscriptionAudioUsage
            self.lastThirtyDayEnhancementTokenUsage = lastThirtyDayEnhancementTokenUsage
            self.thisYearTranscriptionAudioUsage = thisYearTranscriptionAudioUsage
            self.thisYearEnhancementTokenUsage = thisYearEnhancementTokenUsage
            self.allTimeTranscriptionAudioUsage = allTimeTranscriptionAudioUsage
            self.allTimeEnhancementTokenUsage = allTimeEnhancementTokenUsage
            self.todayTranscriptionAudioUsage = todayTranscriptionAudioUsage
            self.todayEnhancementTokenUsage = todayEnhancementTokenUsage
            self.todayPeakHours = todayPeakHours
            self.lastSevenDayPeakHours = lastSevenDayPeakHours
            self.lastThirtyDayPeakHours = lastThirtyDayPeakHours
            self.thisYearPeakHours = thisYearPeakHours
            self.allTimePeakHours = allTimePeakHours
            self.allTimeMonthWords = allTimeMonthWords
            self.allTimeDayWords = allTimeDayWords
            self.firstMetricDate = firstMetricDate
            self.windows = windows
            self.now = now
            self.calendar = calendar
            self.todayProductivity = todayProductivity
            self.lastSevenDayProductivity = lastSevenDayProductivity
            self.lastThirtyDayProductivity = lastThirtyDayProductivity
            self.thisYearProductivity = thisYearProductivity
            self.thisYearDailyActivity = thisYearDailyActivity
            self.todayHourIndices = todayHourIndices
            self.sevenDayIndices = sevenDayIndices
            self.thirtyDayIndices = thirtyDayIndices
            self.thisYearMonthIndices = thisYearMonthIndices
            self.thisYearDayIndices = thisYearDayIndices
            self.todayActivity = todayActivity
            self.lastSevenDayActivity = lastSevenDayActivity
            self.lastThirtyDayActivity = lastThirtyDayActivity
            self.thisYearActivity = thisYearActivity
            self.allTimeActivity = allTimeActivity
            self.recentSessions = []
            self.highlightDayCount = highlightDayCount
            self.todayStart = todayStart
            self.highlightStart = highlightStart
            self.highlightDayIndices = highlightDayIndices
            self.highlightWords = highlightWords
            self.highlightSessions = highlightSessions
            self.highlightAudio = highlightAudio
            self.previousSevenDayAppWords = previousSevenDayAppWords
            self.previousThirtyDayAppWords = previousThirtyDayAppWords
            self.appTrackingStart = appTrackingStart
            self.dayCache = dayCache
            self.hourCache = hourCache
            self.cachedMonthStart = cachedMonthStart
            self.cachedHour = cachedHour
            self.dayIndices = dayIndices
        }

        func isReusable(at date: Date) -> Bool {
            date < validUntil && Locale.current.identifier == localeIdentifier
                && TimeZone.current.identifier == calendar.timeZone.identifier
        }

        fileprivate mutating func add(_ metric: MetricRow) {
            rowCount += 1
            lastTimestamp = metric.timestamp
            if firstMetricDate == nil {
                firstMetricDate = metric.timestamp
            }

            // Records arrive in order, so only recompute day and hour bounds when they change.
            if !dayCache.contains(metric.timestamp) {
                dayCache = DashboardStatsLoader.boundary(of: .day, for: metric.timestamp, calendar: calendar)
                cachedMonthStart = startOfMonth(for: metric.timestamp, calendar: calendar)
                // Looked up once per day, not per session.
                let day = dayCache.start
                dayIndices = DayIndices(
                    sevenDay: sevenDayIndices[day],
                    thirtyDay: thirtyDayIndices[day],
                    thisYearDay: thisYearDayIndices[day],
                    thisYearMonth: thisYearMonthIndices[cachedMonthStart],
                    highlight: highlightDayIndices[day]
                )
            }
            if !hourCache.contains(metric.timestamp) {
                hourCache = DashboardStatsLoader.boundary(of: .hour, for: metric.timestamp, calendar: calendar)
                cachedHour = calendar.component(.hour, from: metric.timestamp)
            }

            words += metric.wordCount
            duration += metric.audioDuration

            if windows.todayInterval.contains(metric.timestamp) {
                todayCount += 1
                todayWords += metric.wordCount
                todayDuration += metric.audioDuration
            }

            if windows.recentSevenDayInterval.contains(metric.timestamp) {
                recentSevenDayCount += 1
                recentSevenDayWords += metric.wordCount
                recentSevenDayDuration += metric.audioDuration
            } else if windows.previousSevenDayInterval.contains(metric.timestamp) {
                previousSevenDayCount += 1
                previousSevenDayWords += metric.wordCount
                previousSevenDayDuration += metric.audioDuration
            }

            if windows.recentThirtyDayInterval.contains(metric.timestamp) {
                lastThirtyDayCount += 1
                lastThirtyDayWords += metric.wordCount
                lastThirtyDayDuration += metric.audioDuration
            }

            if windows.thisYearInterval.contains(metric.timestamp) {
                thisYearCount += 1
                thisYearWords += metric.wordCount
                thisYearDuration += metric.audioDuration
            }

            if let todayHourIndex = todayHourIndices[hourCache.start] {
                todayProductivity[todayHourIndex].words += metric.wordCount
            }

            let metricDay = dayCache.start
            if let weekIndex = dayIndices.sevenDay {
                lastSevenDayProductivity[weekIndex].words += metric.wordCount
            }
            if let monthIndex = dayIndices.thirtyDay {
                lastThirtyDayProductivity[monthIndex].words += metric.wordCount
            }
            if windows.thisYearInterval.contains(metric.timestamp) {
                if let thisYearIndex = dayIndices.thisYearMonth {
                    thisYearProductivity[thisYearIndex].words += metric.wordCount
                }
                if let thisYearDayIndex = dayIndices.thisYearDay {
                    thisYearDailyActivity[thisYearDayIndex].words += metric.wordCount
                }
            }
            allTimeMonthWords[cachedMonthStart, default: 0] += metric.wordCount
            allTimeDayWords[metricDay, default: 0] += metric.wordCount

            if let highlightIndex = dayIndices.highlight {
                highlightWords[highlightIndex] += metric.wordCount
                highlightSessions[highlightIndex] += 1
                highlightAudio[highlightIndex] += max(metric.audioDuration, 0)
            }

            if let appID = DashboardStatsLoader.targetAppID(of: metric) {
                // Records arrive oldest first, so the first one seen is the earliest.
                if appTrackingStart == nil {
                    appTrackingStart = metric.timestamp
                }
                if windows.previousSevenDayInterval.contains(metric.timestamp) {
                    previousSevenDayAppWords[appID, default: 0] += metric.wordCount
                }
                if windows.previousThirtyDayInterval.contains(metric.timestamp) {
                    previousThirtyDayAppWords[appID, default: 0] += metric.wordCount
                }
            }

            allTimeActivity.add(metric)
            if windows.todayInterval.contains(metric.timestamp) {
                todayActivity.add(metric)
            }
            if windows.recentSevenDayInterval.contains(metric.timestamp) {
                lastSevenDayActivity.add(metric)
                recentSessions.append(
                    DashboardSessionSample(
                        timestamp: metric.timestamp,
                        audioDuration: metric.audioDuration,
                        enhancementFailed: metric.enhancementFailed
                    )
                )
                // Keep the newest; trim in chunks so it isn't shifted on every session.
                if recentSessions.count > DashboardSessionSample.limit + 500 {
                    recentSessions.removeFirst(recentSessions.count - DashboardSessionSample.limit)
                }
            }
            if windows.recentThirtyDayInterval.contains(metric.timestamp) {
                lastThirtyDayActivity.add(metric)
            }
            if windows.thisYearInterval.contains(metric.timestamp) {
                thisYearActivity.add(metric)
            }

            let metricHour = cachedHour

            if windows.todayInterval.contains(metric.timestamp) {
                DashboardStatsLoader.addModelPerformance(
                    for: metric,
                    transcriptionPerformance: &todayTranscriptionPerformance,
                    enhancementPerformance: &todayEnhancementPerformance
                )
                DashboardStatsLoader.addModelUsage(
                    for: metric,
                    transcriptionAudioUsage: &todayTranscriptionAudioUsage,
                    enhancementTokenUsage: &todayEnhancementTokenUsage
                )
                DashboardStatsLoader.addPeakHour(for: metric, hour: metricHour, day: metricDay, to: &todayPeakHours)
            }
            if windows.recentSevenDayInterval.contains(metric.timestamp) {
                DashboardStatsLoader.addModelPerformance(
                    for: metric,
                    transcriptionPerformance: &lastSevenDayTranscriptionPerformance,
                    enhancementPerformance: &lastSevenDayEnhancementPerformance
                )
                DashboardStatsLoader.addModelUsage(
                    for: metric,
                    transcriptionAudioUsage: &lastSevenDayTranscriptionAudioUsage,
                    enhancementTokenUsage: &lastSevenDayEnhancementTokenUsage
                )
                DashboardStatsLoader.addPeakHour(for: metric, hour: metricHour, day: metricDay, to: &lastSevenDayPeakHours)
            }
            if windows.recentThirtyDayInterval.contains(metric.timestamp) {
                DashboardStatsLoader.addModelPerformance(
                    for: metric,
                    transcriptionPerformance: &lastThirtyDayTranscriptionPerformance,
                    enhancementPerformance: &lastThirtyDayEnhancementPerformance
                )
                DashboardStatsLoader.addModelUsage(
                    for: metric,
                    transcriptionAudioUsage: &lastThirtyDayTranscriptionAudioUsage,
                    enhancementTokenUsage: &lastThirtyDayEnhancementTokenUsage
                )
                DashboardStatsLoader.addPeakHour(for: metric, hour: metricHour, day: metricDay, to: &lastThirtyDayPeakHours)
            }
            if windows.thisYearInterval.contains(metric.timestamp) {
                DashboardStatsLoader.addModelPerformance(
                    for: metric,
                    transcriptionPerformance: &thisYearTranscriptionPerformance,
                    enhancementPerformance: &thisYearEnhancementPerformance
                )
                DashboardStatsLoader.addModelUsage(
                    for: metric,
                    transcriptionAudioUsage: &thisYearTranscriptionAudioUsage,
                    enhancementTokenUsage: &thisYearEnhancementTokenUsage
                )
                DashboardStatsLoader.addPeakHour(for: metric, hour: metricHour, day: metricDay, to: &thisYearPeakHours)
            }
            DashboardStatsLoader.addModelPerformance(
                for: metric,
                transcriptionPerformance: &allTimeTranscriptionPerformance,
                enhancementPerformance: &allTimeEnhancementPerformance
            )
            DashboardStatsLoader.addModelUsage(
                for: metric,
                transcriptionAudioUsage: &allTimeTranscriptionAudioUsage,
                enhancementTokenUsage: &allTimeEnhancementTokenUsage
            )
            DashboardStatsLoader.addPeakHour(for: metric, hour: metricHour, day: metricDay, to: &allTimePeakHours)
        }

        func makeSummary() -> DashboardStatsSummary {
            var lastSevenDayActivity = lastSevenDayActivity
            var lastThirtyDayActivity = lastThirtyDayActivity

            let allTimeProductivity: [DashboardProductivityPoint] = {
                guard let firstMetricDate else { return [] }
                return DashboardStatsLoader.monthlyProductivityPoints(
                    from: firstMetricDate,
                    through: now,
                    calendar: calendar,
                    wordsByMonth: allTimeMonthWords
                )
            }()
            let allTimeDailyActivity: [DashboardProductivityPoint] = {
                guard let firstMetricDate else { return [] }
                return DashboardStatsLoader.dailyProductivityPoints(
                    from: firstMetricDate,
                    through: now,
                    calendar: calendar,
                    wordsByDay: allTimeDayWords
                )
            }()

            lastSevenDayActivity.previousAppWords = previousSevenDayAppWords
            lastThirtyDayActivity.previousAppWords = previousThirtyDayAppWords

            let streaks = DashboardStatsLoader.streaks(activeDays: Set(allTimeDayWords.keys), today: todayStart, calendar: calendar)
            let highlights = DashboardHighlightData(
                lastDay: todayStart,
                dailyWords: highlightWords,
                dailySessions: highlightSessions,
                dailyAudioDuration: highlightAudio,
                currentStreak: streaks.current,
                longestStreak: streaks.longest
            )

            var summary = DashboardStatsSummary(
                totalCount: rowCount,
                totalWords: words,
                totalDuration: duration,
                todayCount: todayCount,
                todayWords: todayWords,
                todayDuration: todayDuration,
                recentSevenDayCount: recentSevenDayCount,
                recentSevenDayWords: recentSevenDayWords,
                recentSevenDayDuration: recentSevenDayDuration,
                previousSevenDayCount: previousSevenDayCount,
                previousSevenDayWords: previousSevenDayWords,
                previousSevenDayDuration: previousSevenDayDuration,
                lastThirtyDayCount: lastThirtyDayCount,
                lastThirtyDayWords: lastThirtyDayWords,
                lastThirtyDayDuration: lastThirtyDayDuration,
                thisYearCount: thisYearCount,
                thisYearWords: thisYearWords,
                thisYearDuration: thisYearDuration,
                todayProductivity: todayProductivity,
                lastSevenDayProductivity: lastSevenDayProductivity,
                lastThirtyDayProductivity: lastThirtyDayProductivity,
                thisYearProductivity: thisYearProductivity,
                allTimeProductivity: allTimeProductivity,
                thisYearDailyActivity: thisYearDailyActivity,
                allTimeDailyActivity: allTimeDailyActivity,
                todayModelPerformance: DashboardStatsLoader.modelPerformance(
                    transcription: todayTranscriptionPerformance,
                    enhancement: todayEnhancementPerformance
                ),
                lastSevenDayModelPerformance: DashboardStatsLoader.modelPerformance(
                    transcription: lastSevenDayTranscriptionPerformance,
                    enhancement: lastSevenDayEnhancementPerformance
                ),
                lastThirtyDayModelPerformance: DashboardStatsLoader.modelPerformance(
                    transcription: lastThirtyDayTranscriptionPerformance,
                    enhancement: lastThirtyDayEnhancementPerformance
                ),
                thisYearModelPerformance: DashboardStatsLoader.modelPerformance(
                    transcription: thisYearTranscriptionPerformance,
                    enhancement: thisYearEnhancementPerformance
                ),
                allTimeModelPerformance: DashboardStatsLoader.modelPerformance(
                    transcription: allTimeTranscriptionPerformance,
                    enhancement: allTimeEnhancementPerformance
                ),
                todayModelUsage: DashboardStatsLoader.modelUsage(
                    transcriptionAudio: todayTranscriptionAudioUsage,
                    enhancementTokens: todayEnhancementTokenUsage
                ),
                lastSevenDayModelUsage: DashboardStatsLoader.modelUsage(
                    transcriptionAudio: lastSevenDayTranscriptionAudioUsage,
                    enhancementTokens: lastSevenDayEnhancementTokenUsage
                ),
                lastThirtyDayModelUsage: DashboardStatsLoader.modelUsage(
                    transcriptionAudio: lastThirtyDayTranscriptionAudioUsage,
                    enhancementTokens: lastThirtyDayEnhancementTokenUsage
                ),
                thisYearModelUsage: DashboardStatsLoader.modelUsage(
                    transcriptionAudio: thisYearTranscriptionAudioUsage,
                    enhancementTokens: thisYearEnhancementTokenUsage
                ),
                allTimeModelUsage: DashboardStatsLoader.modelUsage(
                    transcriptionAudio: allTimeTranscriptionAudioUsage,
                    enhancementTokens: allTimeEnhancementTokenUsage
                ),
                todayPeakHours: DashboardStatsLoader.peakHoursSummary(from: todayPeakHours),
                lastSevenDayPeakHours: DashboardStatsLoader.peakHoursSummary(from: lastSevenDayPeakHours),
                lastThirtyDayPeakHours: DashboardStatsLoader.peakHoursSummary(from: lastThirtyDayPeakHours),
                thisYearPeakHours: DashboardStatsLoader.peakHoursSummary(from: thisYearPeakHours),
                allTimePeakHours: DashboardStatsLoader.peakHoursSummary(from: allTimePeakHours),
                periodActivity: [
                    DashboardInsightPeriod.today.rawValue: todayActivity,
                    DashboardInsightPeriod.lastSevenDays.rawValue: lastSevenDayActivity,
                    DashboardInsightPeriod.lastThirtyDays.rawValue: lastThirtyDayActivity,
                    DashboardInsightPeriod.thisYear.rawValue: thisYearActivity,
                    DashboardInsightPeriod.allTime.rawValue: allTimeActivity,
                ],
                highlights: highlights,
                appTrackingStart: appTrackingStart
            )
            summary.recentSessions = Array(recentSessions.suffix(DashboardSessionSample.limit))
            return summary
        }
    }
}

/// Positions of the current day in the loader's daily and monthly tables. Nil where the day is outside a table.
fileprivate struct DayIndices {
    var sevenDay: Int?
    var thirtyDay: Int?
    var thisYearDay: Int?
    var thisYearMonth: Int?
    var highlight: Int?
}

/// `start <= date < end`. Unlike `DateInterval.contains`, the end itself is outside.
fileprivate struct HalfOpenInterval {
    static let empty = HalfOpenInterval(start: .distantFuture, end: .distantFuture)
    let start: Date
    let end: Date

    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }
}

/// One session's values, read from SwiftData once; repeated property reads dominated the load.
/// Names are pre-trimmed (nil when empty).
fileprivate struct MetricRow {
    let timestamp: Date
    let wordCount: Int
    let audioDuration: TimeInterval
    let transcriptionModelName: String?
    let transcriptionDuration: TimeInterval?
    let modeName: String?
    let aiEnhancementModelName: String?
    let enhancementDuration: TimeInterval?
    let enhancementEstimatedTokenCount: Int?
    let targetAppBundleID: String?
    let targetAppName: String?

    init(_ metric: SessionMetric) {
        timestamp = metric.timestamp
        wordCount = metric.wordCount
        audioDuration = metric.audioDuration
        transcriptionModelName = sanitizedModelName(metric.transcriptionModelName)
        transcriptionDuration = metric.transcriptionDuration
        modeName = sanitizedModelName(metric.modeName)
        aiEnhancementModelName = sanitizedModelName(metric.aiEnhancementModelName)
        enhancementDuration = metric.enhancementDuration
        enhancementEstimatedTokenCount = metric.enhancementEstimatedTokenCount
        targetAppBundleID = sanitizedModelName(metric.targetAppBundleID)
        targetAppName = sanitizedModelName(metric.targetAppName)
    }

    /// AI enhancement ran but produced no result: a failed enhancement keeps its model name and
    /// records no time.
    var enhancementFailed: Bool {
        aiEnhancementModelName != nil && (enhancementDuration ?? 0) <= 0
    }
}

private func sanitizedModelName(_ name: String?) -> String? {
    guard let name else {
        return nil
    }

    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

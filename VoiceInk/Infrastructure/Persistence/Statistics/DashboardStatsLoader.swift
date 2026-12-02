import Foundation
import SwiftData

enum DashboardStatsLoader {
    /// Builds the summary, adding only new sessions to `previous` while it's still valid, else rebuilding.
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

    /// Adds failed and cancelled recordings from transcripts: their times for the last seven days,
    /// and counts for every period.
    private static func withRecordingOutcomes(
        _ summary: DashboardStatsSummary,
        context: ModelContext
    ) -> DashboardStatsSummary {
        var summary = summary
        let failed = TranscriptionStatus.failed.rawValue
        let canceled = TranscriptionStatus.canceled.rawValue

        // Transcripts have no index on status, so read the few problem rows once
        // instead of counting each period with its own table scan.
        var descriptor = FetchDescriptor<Transcription>(
            predicate: #Predicate { $0.transcriptionStatus == failed || $0.transcriptionStatus == canceled },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        descriptor.propertiesToFetch = [\.timestamp, \.transcriptionStatus]
        guard let rows = try? context.fetch(descriptor) else { return summary }

        let windows = DashboardPeriodWindows()
        let periodStarts: [(period: DashboardInsightPeriod, start: Date)] = [
            (.today, windows.todayInterval.start),
            (.lastSevenDays, windows.recentSevenDayInterval.start),
            (.lastThirtyDays, windows.recentThirtyDayInterval.start),
            (.thisYear, windows.thisYearInterval.start),
            (.allTime, .distantPast),
        ]
        var failedCounts = Array(repeating: 0, count: periodStarts.count)
        var canceledCounts = Array(repeating: 0, count: periodStarts.count)
        var recentFailures: [Date] = []
        let recentStart = windows.recentSevenDayInterval.start

        for row in rows {
            let timestamp = row.timestamp
            let isFailed = row.transcriptionStatus == failed
            for (index, period) in periodStarts.enumerated() where timestamp >= period.start {
                if isFailed {
                    failedCounts[index] += 1
                } else {
                    canceledCounts[index] += 1
                }
            }
            if isFailed, timestamp >= recentStart {
                recentFailures.append(timestamp)
            }
        }

        var periodOutcomes: [String: DashboardRecordingOutcomes] = [:]
        for (index, period) in periodStarts.enumerated() {
            periodOutcomes[period.period.rawValue] = DashboardRecordingOutcomes(
                failed: failedCounts[index],
                canceled: canceledCounts[index]
            )
        }
        summary.periodRecordingOutcomes = periodOutcomes

        let recent = periodOutcomes[DashboardInsightPeriod.lastSevenDays.rawValue]
        summary.recentFailedCount = recent?.failed
        summary.recentCanceledCount = recent?.canceled
        // The newest, matching the recent sessions they're merged with.
        summary.recentFailureDates = Array(recentFailures.suffix(DashboardSessionSample.limit))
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

    /// Consecutive active days up to today, counted from yesterday when today has no sessions yet.
    private static func currentStreak(activeDays: Set<Date>, today: Date, calendar: Calendar) -> Int {
        var streak = 0
        var cursor = activeDays.contains(today) ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        while activeDays.contains(cursor) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = calendar.startOfDay(for: previous)
        }
        return streak
    }

    /// One point per day from `startDate` through `endDate`, with that day's words.
    private static func dailyPoints(
        from startDate: Date,
        through endDate: Date,
        calendar: Calendar,
        wordsByDay: [Date: Int]
    ) -> [DashboardProductivityPoint] {
        let firstDay = calendar.startOfDay(for: startDate)
        let lastDay = calendar.startOfDay(for: endDate)
        guard let dayCount = calendar.dateComponents([.day], from: firstDay, to: lastDay).day else {
            return []
        }

        return (0...max(dayCount, 0)).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: firstDay) else {
                return nil
            }

            let day = calendar.startOfDay(for: date)
            return DashboardProductivityPoint(date: day, words: wordsByDay[day, default: 0])
        }
    }
}

// MARK: - Per-period totals

/// Running totals for one Insights period.
private struct PeriodAccumulator {
    var totals = DashboardMetricTotals()
    var transcriptionPerformance: [String: ModelPerformanceAccumulator] = [:]
    var enhancementPerformance: [String: ModelPerformanceAccumulator] = [:]
    var transcriptionAudioUsage: [String: TranscriptionAudioUsageAccumulator] = [:]
    var enhancementTokenUsage: [String: EnhancementTokenUsageAccumulator] = [:]
    var peakHours: [Int: DashboardPeakHourAccumulator] = [:]
    var activity = DashboardPeriodActivity()

    mutating func add(_ metric: MetricRow, hour: Int) {
        totals.count += 1
        totals.words += metric.wordCount
        totals.duration += metric.audioDuration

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

        if let modelName = metric.transcriptionModelName, metric.audioDuration > 0 {
            transcriptionAudioUsage[modelName, default: TranscriptionAudioUsageAccumulator()].add(
                audioDuration: metric.audioDuration,
                words: metric.wordCount,
                modeName: metric.modeName,
                enhancementModelName: metric.aiEnhancementModelName
            )
        }

        if let modelName = metric.aiEnhancementModelName {
            enhancementTokenUsage[modelName, default: EnhancementTokenUsageAccumulator()].add(
                tokens: max(metric.enhancementEstimatedTokenCount ?? 0, 0),
                modeName: metric.modeName
            )
        }

        peakHours[hour, default: DashboardPeakHourAccumulator()].add(words: metric.wordCount)
        activity.add(metric)
    }

    var modelPerformance: [ModelPerformanceSummary] {
        let transcriptionSummaries = transcriptionPerformance.map { name, accumulator in
            accumulator.summary(kind: .transcription, name: name)
        }
        let enhancementSummaries = enhancementPerformance.map { name, accumulator in
            accumulator.summary(kind: .enhancement, name: name)
        }

        return transcriptionSummaries.sortedForPerformanceDisplay() + enhancementSummaries.sortedForPerformanceDisplay()
    }

    var modelUsage: ModelUsageSummary {
        let transcriptionSummaries =
            transcriptionAudioUsage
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
            enhancementTokenUsage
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

    /// Words per hour of the day, and the busiest two-hour window.
    var peakHoursSummary: DashboardPeakHoursSummary {
        let hourlyActivity = (0..<24).map { hour in
            DashboardHourlyActivityPoint(hour: hour, wordCount: peakHours[hour]?.wordCount ?? 0)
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
        return ModelPerformanceSummary(
            kind: kind,
            name: name,
            sessionCount: sessionCount,
            averageProcessingDuration: sessionCount > 0 ? totalProcessingDuration / Double(sessionCount) : nil,
            averageSpeedFactor: totalProcessingDuration > 0 && totalAudioDuration > 0
                ? totalAudioDuration / totalProcessingDuration : nil,
            fastProcessingDuration: percentile(sorted, 0.1),
            typicalProcessingDuration: percentile(sorted, 0.5),
            slowProcessingDuration: percentile(sorted, 0.9)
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

        if let appID = metric.targetAppBundleID {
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
        }

        if metric.aiEnhancementModelName != nil {
            if metric.enhancementFailed {
                failedEnhancementCount += 1
            } else {
                enhancedSessionCount += 1
            }
        }

        // The whole wait, split by whether AI polished the text. Failed AI runs fit neither.
        if let transcriptionDuration = metric.transcriptionDuration, transcriptionDuration > 0 {
            if metric.aiEnhancementModelName == nil {
                Self.record(transcriptionDuration, in: &plainWaitHistogram)
            } else if let enhancementDuration = metric.enhancementDuration, enhancementDuration > 0 {
                Self.record(transcriptionDuration + enhancementDuration, in: &enhancedWaitHistogram)
            }
        }
    }

    static func record(_ duration: TimeInterval, in histogram: inout [Int]?) {
        if histogram == nil {
            histogram = Array(repeating: 0, count: ModelTimeHistogram.binCount)
        }
        histogram?[ModelTimeHistogram.bin(for: duration)] += 1
    }
}

private struct DashboardPeakHourAccumulator {
    var wordCount = 0
    var sessionCount = 0

    mutating func add(words: Int) {
        wordCount += words
        sessionCount += 1
    }
}

// MARK: - Accumulator

extension DashboardStatsLoader {
    /// Running totals behind the summary; a value type, so a cancelled refresh can't corrupt it.
    struct Accumulator: @unchecked Sendable {
        /// Valid until the end of the hour they were started in.
        let validUntil: Date
        let localeIdentifier: String
        private(set) var rowCount = 0
        private(set) var lastTimestamp: Date?

        fileprivate let windows: DashboardPeriodWindows
        fileprivate let calendar: Calendar
        fileprivate let todayStart: Date
        /// Day start to index in the daily highlight arrays.
        fileprivate let highlightDayIndices: [Date: Int]

        fileprivate var today = PeriodAccumulator()
        fileprivate var lastSevenDays = PeriodAccumulator()
        fileprivate var lastThirtyDays = PeriodAccumulator()
        fileprivate var thisYear = PeriodAccumulator()
        fileprivate var allTime = PeriodAccumulator()

        fileprivate var firstMetricDate: Date?
        fileprivate var allTimeDayWords: [Date: Int] = [:]
        fileprivate var highlightWords: [Int]
        fileprivate var highlightSessions: [Int]
        fileprivate var recentSessions: [DashboardSessionSample] = []

        // Records arrive in order, so day and hour bounds are only recomputed when they change.
        fileprivate var dayCache = HalfOpenInterval.empty
        fileprivate var hourCache = HalfOpenInterval.empty
        fileprivate var cachedHour = 0
        fileprivate var cachedHighlightIndex: Int?

        init(startedAt date: Date = Date()) {
            // Lay windows out to the end of this hour so later sessions still fit.
            let hourCalendar = DashboardPeriodWindows.dashboardCalendar()
            let hourEnd = hourCalendar.dateInterval(of: .hour, for: date)?.end ?? date
            let effectiveNow = max(date, hourEnd.addingTimeInterval(-0.001))
            validUntil = hourEnd
            localeIdentifier = Locale.current.identifier

            let windows = DashboardPeriodWindows(now: effectiveNow)
            let calendar = windows.calendar
            let highlightDayCount = DashboardHighlightData.dayCount
            let todayStart = calendar.startOfDay(for: windows.now)
            let highlightStart =
                calendar.date(byAdding: .day, value: -(highlightDayCount - 1), to: todayStart) ?? todayStart

            self.windows = windows
            self.calendar = calendar
            self.todayStart = todayStart
            self.highlightDayIndices = Dictionary(
                (0..<highlightDayCount).compactMap { offset -> (Date, Int)? in
                    guard let date = calendar.date(byAdding: .day, value: offset, to: highlightStart) else {
                        return nil
                    }
                    return (calendar.startOfDay(for: date), offset)
                },
                uniquingKeysWith: { first, _ in first }
            )
            self.highlightWords = Array(repeating: 0, count: highlightDayCount)
            self.highlightSessions = Array(repeating: 0, count: highlightDayCount)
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

            if !dayCache.contains(metric.timestamp) {
                dayCache = DashboardStatsLoader.boundary(of: .day, for: metric.timestamp, calendar: calendar)
                // Looked up once per day, not per session.
                cachedHighlightIndex = highlightDayIndices[dayCache.start]
            }
            if !hourCache.contains(metric.timestamp) {
                hourCache = DashboardStatsLoader.boundary(of: .hour, for: metric.timestamp, calendar: calendar)
                cachedHour = calendar.component(.hour, from: metric.timestamp)
            }

            allTimeDayWords[dayCache.start, default: 0] += metric.wordCount
            if let highlightIndex = cachedHighlightIndex {
                highlightWords[highlightIndex] += metric.wordCount
                highlightSessions[highlightIndex] += 1
            }

            allTime.add(metric, hour: cachedHour)
            if windows.todayInterval.contains(metric.timestamp) {
                today.add(metric, hour: cachedHour)
            }
            if windows.recentSevenDayInterval.contains(metric.timestamp) {
                lastSevenDays.add(metric, hour: cachedHour)
                recentSessions.append(
                    DashboardSessionSample(timestamp: metric.timestamp, enhancementFailed: metric.enhancementFailed)
                )
                // Keep the newest; trim in chunks so it isn't shifted on every session.
                if recentSessions.count > DashboardSessionSample.limit + 500 {
                    recentSessions.removeFirst(recentSessions.count - DashboardSessionSample.limit)
                }
            }
            if windows.recentThirtyDayInterval.contains(metric.timestamp) {
                lastThirtyDays.add(metric, hour: cachedHour)
            }
            if windows.thisYearInterval.contains(metric.timestamp) {
                thisYear.add(metric, hour: cachedHour)
            }
        }

        func makeSummary() -> DashboardStatsSummary {
            let allTimeDailyActivity = firstMetricDate.map { firstMetricDate in
                DashboardStatsLoader.dailyPoints(
                    from: firstMetricDate,
                    through: windows.now,
                    calendar: calendar,
                    wordsByDay: allTimeDayWords
                )
            } ?? []

            let highlights = DashboardHighlightData(
                lastDay: todayStart,
                dailyWords: highlightWords,
                dailySessions: highlightSessions,
                currentStreak: DashboardStatsLoader.currentStreak(
                    activeDays: Set(allTimeDayWords.keys), today: todayStart, calendar: calendar)
            )

            var summary = DashboardStatsSummary(
                totalCount: rowCount,
                totalWords: allTime.totals.words,
                totalDuration: allTime.totals.duration,
                todayCount: today.totals.count,
                todayWords: today.totals.words,
                todayDuration: today.totals.duration,
                recentSevenDayCount: lastSevenDays.totals.count,
                recentSevenDayWords: lastSevenDays.totals.words,
                recentSevenDayDuration: lastSevenDays.totals.duration,
                lastThirtyDayCount: lastThirtyDays.totals.count,
                lastThirtyDayWords: lastThirtyDays.totals.words,
                lastThirtyDayDuration: lastThirtyDays.totals.duration,
                thisYearCount: thisYear.totals.count,
                thisYearWords: thisYear.totals.words,
                thisYearDuration: thisYear.totals.duration,
                allTimeDailyActivity: allTimeDailyActivity,
                todayModelPerformance: today.modelPerformance,
                lastSevenDayModelPerformance: lastSevenDays.modelPerformance,
                lastThirtyDayModelPerformance: lastThirtyDays.modelPerformance,
                thisYearModelPerformance: thisYear.modelPerformance,
                allTimeModelPerformance: allTime.modelPerformance,
                todayModelUsage: today.modelUsage,
                lastSevenDayModelUsage: lastSevenDays.modelUsage,
                lastThirtyDayModelUsage: lastThirtyDays.modelUsage,
                thisYearModelUsage: thisYear.modelUsage,
                allTimeModelUsage: allTime.modelUsage,
                todayPeakHours: today.peakHoursSummary,
                lastSevenDayPeakHours: lastSevenDays.peakHoursSummary,
                lastThirtyDayPeakHours: lastThirtyDays.peakHoursSummary,
                thisYearPeakHours: thisYear.peakHoursSummary,
                allTimePeakHours: allTime.peakHoursSummary,
                periodActivity: [
                    DashboardInsightPeriod.today.rawValue: today.activity,
                    DashboardInsightPeriod.lastSevenDays.rawValue: lastSevenDays.activity,
                    DashboardInsightPeriod.lastThirtyDays.rawValue: lastThirtyDays.activity,
                    DashboardInsightPeriod.thisYear.rawValue: thisYear.activity,
                    DashboardInsightPeriod.allTime.rawValue: allTime.activity,
                ],
                highlights: highlights
            )
            summary.recentSessions = Array(recentSessions.suffix(DashboardSessionSample.limit))
            return summary
        }
    }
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

/// One session's values, read from SwiftData once for speed. Names are trimmed, nil when empty.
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
        transcriptionModelName = nonEmptyTrimmed(metric.transcriptionModelName)
        transcriptionDuration = metric.transcriptionDuration
        modeName = nonEmptyTrimmed(metric.modeName)
        aiEnhancementModelName = nonEmptyTrimmed(metric.aiEnhancementModelName)
        enhancementDuration = metric.enhancementDuration
        enhancementEstimatedTokenCount = metric.enhancementEstimatedTokenCount
        targetAppBundleID = nonEmptyTrimmed(metric.targetAppBundleID)
        targetAppName = nonEmptyTrimmed(metric.targetAppName)
    }

    /// Enhancement ran but failed: the model name is kept but no time is recorded.
    var enhancementFailed: Bool {
        aiEnhancementModelName != nil && (enhancementDuration ?? 0) <= 0
    }
}

/// The text without surrounding whitespace, or nil when that leaves nothing.
private func nonEmptyTrimmed(_ text: String?) -> String? {
    guard let text else {
        return nil
    }

    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

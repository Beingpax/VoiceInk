import Foundation
import SwiftData
import XCTest

@testable import VoiceInk

@MainActor
final class DashboardStatsLoaderTests: XCTestCase {
    func testPeriodBoundariesKeepTotalsModelSummariesAndActivity() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let windows = windows(at: "2026-10-08T13:00:00Z")
        let timestamps = [
            "2025-12-31T22:59:59Z", "2025-12-31T23:00:00Z",
            "2026-09-08T22:00:00Z", "2026-09-08T21:59:59Z",
            "2026-09-24T22:00:00Z", "2026-10-01T22:00:00Z",
            "2026-10-01T21:59:59Z", "2026-10-07T22:00:00Z",
            "2026-10-08T13:00:00Z", "2026-10-08T14:00:00Z",
            "2026-10-08T22:00:00Z",
        ]
        for (index, timestamp) in timestamps.enumerated() {
            let words = 1 << index
            context.insert(metric(at: date(timestamp), words: words, audio: Double(words * 2)))
        }
        try context.save()

        let summary = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows).summary

        XCTAssertEqual(summary.total, DashboardMetricTotals(count: 11, words: 2_047, duration: 4_094))
        // Periods run to the end of today, so later sessions today count; tomorrow's midnight does not.
        assertPeriod(summary, period: .today, count: 3, words: 896)
        assertPeriod(summary, period: .lastSevenDays, count: 4, words: 928)
        assertPeriod(summary, period: .lastThirtyDays, count: 7, words: 1_012)
        assertPeriod(summary, period: .thisYear, count: 9, words: 1_022)
        assertPeriod(summary, period: .allTime, count: 11, words: 2_047)
        XCTAssertEqual(summary.recentSessions?.count, 4)
        // Daily activity runs from the first session's day through today.
        XCTAssertEqual(summary.allTimeDailyActivity.count, 282)
        XCTAssertEqual(summary.allTimeDailyActivity.first?.date, date("2025-12-30T23:00:00Z"))
        XCTAssertEqual(summary.allTimeDailyActivity.last?.date, date("2026-10-07T22:00:00Z"))
        XCTAssertEqual(summary.allTimeDailyActivity.map(\.words).reduce(0, +), 1_023)
        XCTAssertEqual(summary.allTimeDailyActivity.last?.words, 896)
        let highlights = try XCTUnwrap(summary.highlights)
        XCTAssertEqual(highlights.lastDay, date("2026-10-07T22:00:00Z"))
        XCTAssertEqual(highlights.dailyWords.count, DashboardHighlightData.dayCount)
        XCTAssertEqual(highlights.dailyWords.reduce(0, +), 1_023)
        XCTAssertEqual(highlights.dailySessions.reduce(0, +), 10)
        XCTAssertEqual(highlights.dailyWords.last, 896)
        XCTAssertEqual(highlights.dailySessions.last, 3)
        XCTAssertEqual(highlights.currentStreak, 1)
        // Hour 23 (1 + 8 + 64) and hour 0 (2 + 4 + 16 + 32 + 128 + 1,024) form the window across midnight.
        XCTAssertEqual(summary.allTimePeakHours.startHour, 23)
        XCTAssertEqual(summary.allTimePeakHours.endHour, 1)
        XCTAssertEqual(summary.allTimePeakHours.wordCount, 1_279)
        XCTAssertEqual(summary.allTimePeakHours.sessionCount, 9)
        XCTAssertEqual(summary.allTimePeakHours.hourlyActivity[0].wordCount, 1_206)
        XCTAssertEqual(summary.allTimePeakHours.hourlyActivity[23].wordCount, 73)
        XCTAssertEqual(summary.todayPeakHours.startHour, 15)
        XCTAssertEqual(summary.todayPeakHours.endHour, 17)
        XCTAssertEqual(summary.todayPeakHours.wordCount, 768)
        XCTAssertEqual(summary.todayPeakHours.sessionCount, 2)
        XCTAssertEqual(try JSONDecoder().decode(DashboardStatsSummary.self, from: JSONEncoder().encode(summary)), summary)
    }

    func testMissingNamesNonpositiveDurationsTokensAndModelOrdering() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let windows = windows(at: "2026-10-08T13:00:00Z")
        let records = [
            metric(at: windows.now, audio: 10, transcription: " \n", enhancement: " ", tokens: 200),
            metric(at: windows.now, audio: 5, transcription: " A ", processing: 0, enhancement: "X", enhancementTime: 0, tokens: nil),
            metric(at: windows.now, audio: -3, transcription: "A", processing: 2, enhancement: "X", enhancementTime: 3, tokens: -12, mode: "  "),
            metric(
                at: windows.now, audio: 10, transcription: "B", processing: 1, enhancement: " Y ", enhancementTime: 1, tokens: 20,
                mode: " Email ", appBundleID: " com.apple.mail ", appName: " "
            ),
            metric(at: windows.now, audio: 0, transcription: nil, processing: nil, enhancement: nil, enhancementTime: nil),
        ]
        for record in records { context.insert(record) }
        try context.save()

        let summary = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows).summary

        XCTAssertEqual(summary.totalDuration, 22)
        XCTAssertEqual(summary.allTimeModelPerformance, [
            performance(.transcription, "A", averageProcessingDuration: 2),
            performance(.transcription, "B", averageProcessingDuration: 1, averageSpeedFactor: 10),
            performance(.enhancement, "X", averageProcessingDuration: 3),
            performance(.enhancement, "Y", averageProcessingDuration: 1),
        ])
        XCTAssertEqual(summary.allTimeModelUsage, ModelUsageSummary(
            transcriptionModels: [
                TranscriptionModelUsage(
                    name: "B", sessionCount: 1, totalAudioDuration: 10, wordCount: 10,
                    modeSessionCounts: ["Email": 1], pairedEnhancementCounts: ["Y": 1]
                ),
                TranscriptionModelUsage(
                    name: "A", sessionCount: 1, totalAudioDuration: 5, wordCount: 10,
                    modeSessionCounts: [:], pairedEnhancementCounts: ["X": 1]
                ),
            ],
            enhancementModels: [
                EnhancementTokenUsage(name: "Y", sessionCount: 1, estimatedTokens: 20, modeSessionCounts: ["Email": 1]),
                EnhancementTokenUsage(name: "X", sessionCount: 2, estimatedTokens: 0, modeSessionCounts: [:]),
            ]
        ))
        let activity = summary.activity(for: .allTime)
        XCTAssertEqual(activity.sessionCount, 5)
        XCTAssertEqual(activity.enhancedSessionCount, 2)
        XCTAssertEqual(activity.failedEnhancementCount, 1)
        XCTAssertEqual(activity.modeSessionCounts, ["Email": 1])
        XCTAssertEqual(activity.modeWordCounts, ["Email": 10])
        XCTAssertEqual(activity.appUsage, [
            "com.apple.mail": DashboardAppUsage(bundleID: "com.apple.mail", name: "com.apple.mail", words: 10, sessions: 1),
        ])
        XCTAssertEqual(activity.plainWaitHistogram, histogram([0.5]))
        XCTAssertEqual(activity.enhancedWaitHistogram, histogram([5, 2]))
        XCTAssertEqual(summary.recentSessions?.map(\.enhancementFailed).filter { $0 }.count, 1)
    }

    func testReloadIncludesArrivalsBackfilledValuesAndDeletions() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let windows = windows(at: "2026-10-08T13:00:00Z")
        let first = metric(at: windows.now, words: 10, tokens: nil)
        context.insert(first)
        try context.save()
        let initial = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows)

        context.insert(metric(at: windows.now.addingTimeInterval(60), words: 5, tokens: 7))
        try context.save()
        let arrived = try await DashboardStatsLoader.load(from: container, reusing: initial.accumulator, windows: windows)
        let arrivedRebuilt = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows)

        first.enhancementEstimatedTokenCount = 40
        first.wordCount = 20
        context.insert(metric(at: windows.now.addingTimeInterval(-86_400), words: 30, tokens: 50))
        try context.save()
        // Edits are invisible to reused totals, so the cache discards them after a backfill.
        let updated = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows)
        // A session older than the newest one cannot be appended, so reuse rebuilds.
        let backdated = try await DashboardStatsLoader.load(from: container, reusing: arrived.accumulator, windows: windows)
        context.delete(first)
        try context.save()
        let deleted = try await DashboardStatsLoader.load(from: container, reusing: updated.accumulator, windows: windows)
        try context.delete(model: SessionMetric.self)
        try context.save()
        let empty = try await DashboardStatsLoader.load(from: container, reusing: deleted.accumulator, windows: windows)

        XCTAssertEqual(initial.summary.totalWords, 10)
        XCTAssertEqual(initial.summary.allTimeModelUsage.enhancementModels.first?.estimatedTokens, 0)
        XCTAssertEqual(arrived.summary, arrivedRebuilt.summary)
        XCTAssertEqual(arrived.accumulator.rowCount, 2)
        XCTAssertEqual(arrived.summary.todayCount, 2)
        XCTAssertEqual(arrived.summary.todayWords, 15)
        XCTAssertEqual(arrived.summary.allTimeModelUsage.enhancementModels.first?.estimatedTokens, 7)
        XCTAssertEqual(updated.summary.totalCount, 3)
        XCTAssertEqual(updated.summary.totalWords, 55)
        XCTAssertEqual(updated.summary.todayWords, 25)
        XCTAssertEqual(updated.summary.allTimeModelUsage.enhancementModels.first?.estimatedTokens, 97)
        XCTAssertEqual(backdated.summary, updated.summary)
        XCTAssertEqual(deleted.summary.totalCount, 2)
        XCTAssertEqual(deleted.summary.totalWords, 35)
        XCTAssertEqual(deleted.summary.todayCount, 1)
        XCTAssertEqual(deleted.summary.todayWords, 5)
        XCTAssertEqual(deleted.summary.allTimeModelUsage.enhancementModels.first?.estimatedTokens, 57)
        XCTAssertEqual(empty.summary.totalCount, 0)
        XCTAssertEqual(empty.accumulator.rowCount, 0)
        XCTAssertTrue(empty.summary.allTimeDailyActivity.isEmpty)
        XCTAssertTrue(empty.summary.allTimeModelPerformance.isEmpty)
        XCTAssertEqual(empty.summary.allTimeModelUsage, .empty)
        XCTAssertEqual(empty.summary.allTimePeakHours, .empty)
        XCTAssertEqual(empty.summary.todayPeakHours.hourlyActivity.count, 24)
        XCTAssertEqual(empty.summary.highlights?.hasData, false)
        XCTAssertEqual(empty.summary.recentSessions, [])
    }

    func testCalendarTimeZoneAndDayChangesRebucketWithoutReuse() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        // Madrid moves from CET to CEST at 01:00 UTC on 29 March 2026.
        context.insert(metric(at: date("2026-03-29T00:30:00Z"), words: 10))
        context.insert(metric(at: date("2026-03-29T01:30:00Z"), words: 20))
        // Inside Hebrew year 5786 (from 23 September 2025) but not Gregorian 2026.
        context.insert(metric(at: date("2025-10-01T10:00:00Z"), words: 5))
        try context.save()
        let madrid = windows(at: "2026-03-29T12:00:00Z")
        var losAngeles = madrid.calendar
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = madrid.calendar.timeZone
        hebrew.firstWeekday = madrid.calendar.firstWeekday
        let tomorrow = windows(at: "2026-03-30T12:00:00Z")
        let losAngelesWindows = DashboardPeriodWindows(now: madrid.now, calendar: losAngeles)
        let hebrewWindows = DashboardPeriodWindows(now: madrid.now, calendar: hebrew)

        let original = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: madrid)
        let shifted = try await DashboardStatsLoader.load(from: container, reusing: original.accumulator, windows: losAngelesWindows)
        let nextDay = try await DashboardStatsLoader.load(from: container, reusing: original.accumulator, windows: tomorrow)
        let changedCalendar = try await DashboardStatsLoader.load(from: container, reusing: original.accumulator, windows: hebrewWindows)

        XCTAssertEqual(original.accumulator.validUntil, date("2026-03-29T22:00:00Z"))
        XCTAssertTrue(original.accumulator.isReusable(at: madrid.now, calendar: madrid.calendar))
        XCTAssertFalse(original.accumulator.isReusable(at: madrid.now, calendar: losAngeles))
        XCTAssertFalse(original.accumulator.isReusable(at: madrid.now, calendar: hebrew))
        XCTAssertFalse(original.accumulator.isReusable(at: tomorrow.now, calendar: madrid.calendar))
        let shiftedRebuilt = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: losAngelesWindows)
        let nextDayRebuilt = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: tomorrow)
        let changedCalendarRebuilt = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: hebrewWindows)
        XCTAssertEqual(shifted.summary, shiftedRebuilt.summary)
        XCTAssertEqual(nextDay.summary, nextDayRebuilt.summary)
        XCTAssertEqual(changedCalendar.summary, changedCalendarRebuilt.summary)

        XCTAssertEqual(original.summary.todayWords, 30)
        XCTAssertEqual(original.summary.todayPeakHours.hourlyActivity[1].wordCount, 10)
        XCTAssertEqual(original.summary.todayPeakHours.hourlyActivity[2].wordCount, 0)
        XCTAssertEqual(original.summary.todayPeakHours.hourlyActivity[3].wordCount, 20)
        XCTAssertEqual(original.summary.allTimeDailyActivity.last, DashboardProductivityPoint(date: date("2026-03-28T23:00:00Z"), words: 30))
        XCTAssertEqual(original.summary.thisYearWords, 30)
        XCTAssertEqual(shifted.summary.todayWords, 0)
        XCTAssertEqual(shifted.summary.recentSevenDayWords, 30)
        XCTAssertEqual(shifted.summary.allTimeDailyActivity.suffix(2).map(\.words), [30, 0])
        XCTAssertEqual(shifted.summary.highlights?.dailyWords.suffix(2), [30, 0])
        XCTAssertEqual(shifted.summary.allTimePeakHours.hourlyActivity[17].wordCount, 10)
        XCTAssertEqual(shifted.summary.allTimePeakHours.hourlyActivity[18].wordCount, 20)
        XCTAssertEqual(nextDay.summary.todayWords, 0)
        XCTAssertEqual(nextDay.summary.recentSevenDayWords, 30)
        XCTAssertEqual(nextDay.summary.highlights?.dailyWords.suffix(2), [30, 0])
        XCTAssertEqual(changedCalendar.summary.total, original.summary.total)
        XCTAssertEqual(changedCalendar.summary.thisYearWords, 35)
        XCTAssertEqual(changedCalendar.summary.allTimeDailyActivity, original.summary.allTimeDailyActivity)
        XCTAssertEqual(changedCalendar.summary.allTimeDailyActivity.map(\.words).reduce(0, +), 35)
    }

    func testTimestampTiesAcrossBatchesAndCancellation() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let windows = windows(at: "2026-10-08T13:00:00Z")
        for index in 0..<10_003 {
            context.insert(metric(at: windows.now, words: index % 5, audio: 1, tokens: 3))
            if index % 1_000 == 999 { try context.save() }
        }
        try context.save()

        let cancelled = Task { try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("A cancelled reconstruction must not return a summary")
        } catch is CancellationError {
        }
        let result = try await DashboardStatsLoader.load(from: container, reusing: nil, windows: windows)
        let summary = result.summary

        XCTAssertEqual(result.accumulator.rowCount, 10_003)
        XCTAssertEqual(summary.totalCount, 10_003)
        XCTAssertEqual(summary.totalWords, 20_003)
        XCTAssertEqual(summary.totalDuration, 10_003)
        XCTAssertEqual(summary.todayCount, 10_003)
        XCTAssertEqual(summary.todayModelUsage.transcriptionModels.first?.sessionCount, 10_003)
        XCTAssertEqual(summary.todayModelUsage.enhancementModels.first?.estimatedTokens, 30_009)
        XCTAssertEqual(summary.todayPeakHours.hourlyActivity[15].wordCount, 20_003)
        XCTAssertEqual(summary.todayPeakHours.sessionCount, 10_003)
        XCTAssertEqual(summary.activity(for: .today).sessionCount, 10_003)
        XCTAssertEqual(summary.allTimeDailyActivity, [DashboardProductivityPoint(date: date("2026-10-07T22:00:00Z"), words: 20_003)])
        XCTAssertEqual(summary.highlights?.dailySessions.last, 10_003)
        XCTAssertEqual(summary.recentSessions?.count, DashboardSessionSample.limit)
        // Past the exact-duration cap, percentiles come from a histogram with bins about 4% wide.
        let typical = try XCTUnwrap(summary.todayModelPerformance.first?.typicalProcessingDuration)
        XCTAssertEqual(typical, 0.5, accuracy: 0.03)
    }

    func testSnapshotEnvironmentAndDashboardDayValidationRemainCompatible() {
        let now = date("2026-10-08T13:00:00Z")
        let calendar = windows(at: "2026-10-08T13:00:00Z").calendar
        // Mirrors DashboardStatsSnapshotStore.currentVersion, which is private.
        let currentVersion = 13
        let metadata = DashboardStatsSnapshotStore.Metadata(
            version: currentVersion, generatedAt: now, metricCount: 10,
            localeIdentifier: Locale.current.identifier, timeZoneIdentifier: TimeZone.current.identifier
        )
        let olderVersion = DashboardStatsSnapshotStore.Metadata(
            version: currentVersion - 1, generatedAt: now, metricCount: 10,
            localeIdentifier: Locale.current.identifier, timeZoneIdentifier: TimeZone.current.identifier
        )
        let otherLocale = DashboardStatsSnapshotStore.Metadata(
            version: currentVersion, generatedAt: now, metricCount: 10,
            localeIdentifier: "other-locale", timeZoneIdentifier: TimeZone.current.identifier
        )
        let otherTimeZone = DashboardStatsSnapshotStore.Metadata(
            version: currentVersion, generatedAt: now, metricCount: 10,
            localeIdentifier: Locale.current.identifier, timeZoneIdentifier: "other-time-zone"
        )

        XCTAssertTrue(metadata.matchesCurrentEnvironment)
        XCTAssertFalse(olderVersion.matchesCurrentEnvironment)
        XCTAssertFalse(otherLocale.matchesCurrentEnvironment)
        XCTAssertFalse(otherTimeZone.matchesCurrentEnvironment)
        XCTAssertTrue(metadata.wasGeneratedInCurrentDashboardDay(now: now, calendar: calendar))
        XCTAssertFalse(metadata.wasGeneratedInCurrentDashboardDay(now: date("2026-10-08T22:00:00Z"), calendar: calendar))
    }

    private func assertPeriod(
        _ summary: DashboardStatsSummary,
        period: DashboardInsightPeriod,
        count: Int,
        words: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let duration = Double(words * 2)
        XCTAssertEqual(summary.totals(for: period), DashboardMetricTotals(count: count, words: words, duration: duration), file: file, line: line)
        XCTAssertEqual(summary.modelPerformance(for: period), [
            performance(.transcription, "Parakeet", sessionCount: count, averageProcessingDuration: 0.5, averageSpeedFactor: duration / (Double(count) * 0.5)),
            performance(.enhancement, "Refine", sessionCount: count, averageProcessingDuration: 0.25),
        ], file: file, line: line)
        XCTAssertEqual(summary.modelUsage(for: period), ModelUsageSummary(
            transcriptionModels: [
                TranscriptionModelUsage(
                    name: "Parakeet", sessionCount: count, totalAudioDuration: duration, wordCount: words,
                    modeSessionCounts: [:], pairedEnhancementCounts: ["Refine": count]
                ),
            ],
            enhancementModels: [
                EnhancementTokenUsage(name: "Refine", sessionCount: count, estimatedTokens: count * 10, modeSessionCounts: [:]),
            ]
        ), file: file, line: line)
        XCTAssertEqual(summary.activity(for: period), DashboardPeriodActivity(
            sessionCount: count,
            enhancedSessionCount: count,
            enhancedWaitHistogram: histogram(Array(repeating: 0.75, count: count))
        ), file: file, line: line)
        let peakHours = summary.peakHours(for: period)
        XCTAssertEqual(peakHours.hourlyActivity.count, 24, file: file, line: line)
        XCTAssertEqual(peakHours.hourlyActivity.map(\.wordCount).reduce(0, +), words, file: file, line: line)
    }

    private func performance(
        _ kind: ModelInsightKind,
        _ name: String,
        sessionCount: Int = 1,
        averageProcessingDuration: TimeInterval,
        averageSpeedFactor: Double? = nil
    ) -> ModelPerformanceSummary {
        // Every session of a model has the same duration, so each percentile equals it.
        ModelPerformanceSummary(
            kind: kind, name: name, sessionCount: sessionCount,
            averageProcessingDuration: averageProcessingDuration, averageSpeedFactor: averageSpeedFactor,
            fastProcessingDuration: averageProcessingDuration,
            typicalProcessingDuration: averageProcessingDuration,
            slowProcessingDuration: averageProcessingDuration
        )
    }

    private func histogram(_ durations: [TimeInterval]) -> [Int] {
        var bins = Array(repeating: 0, count: ModelTimeHistogram.binCount)
        for duration in durations {
            bins[ModelTimeHistogram.bin(for: duration)] += 1
        }
        return bins
    }

    private func makeContainer() throws -> ModelContainer {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return try ModelContainer(
            for: SessionMetric.self, RecordingOutcome.self,
            configurations: ModelConfiguration(url: directory.appendingPathComponent("metrics.store"), cloudKitDatabase: .none)
        )
    }

    private func windows(at timestamp: String) -> DashboardPeriodWindows {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return DashboardPeriodWindows(now: date(timestamp), calendar: calendar)
    }

    private func date(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }

    private func metric(
        at timestamp: Date,
        words: Int = 10,
        audio: TimeInterval = 2,
        transcription: String? = " Parakeet\n",
        processing: TimeInterval? = 0.5,
        enhancement: String? = " Refine ",
        enhancementTime: TimeInterval? = 0.25,
        tokens: Int? = 10,
        mode: String? = nil,
        appBundleID: String? = nil,
        appName: String? = nil
    ) -> SessionMetric {
        SessionMetric(
            transcriptionId: UUID(), timestamp: timestamp, wordCount: words,
            audioDuration: audio, transcriptionModelName: transcription,
            transcriptionDuration: processing, speedFactor: 999, modeName: mode,
            aiEnhancementModelName: enhancement, enhancementDuration: enhancementTime,
            enhancementEstimatedTokenCount: tokens,
            targetAppBundleID: appBundleID, targetAppName: appName
        )
    }
}

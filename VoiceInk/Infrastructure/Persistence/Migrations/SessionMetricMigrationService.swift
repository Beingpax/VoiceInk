import Foundation
import OSLog
import SwiftData

@MainActor
final class SessionMetricMigrationService {
    static let shared = SessionMetricMigrationService()

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "SessionMetricMigrationService")
    private let completionKey = "HasCompletedStatsMigration"
    private let tokenBackfillCompletionKey = "HasCompletedStatsTokenBackfillV3"
    private let outcomeBackfillCompletionKey = "HasCompletedRecordingOutcomeBackfill"
    private(set) var isStatsMigrationRunning = false
    private(set) var isTokenBackfillRunning = false
    private(set) var isOutcomeBackfillRunning = false

    var isRunning: Bool {
        isStatsMigrationRunning || isTokenBackfillRunning || isOutcomeBackfillRunning
    }

    private init() {}

    @discardableResult
    func runStatsMigrationIfNeeded(modelContainer: ModelContainer) -> Task<Void, Never>? {
        guard !UserDefaults.standard.bool(forKey: completionKey), !isStatsMigrationRunning else { return nil }
        isStatsMigrationRunning = true

        let logger = self.logger
        let completionKey = self.completionKey

        return Task.detached(priority: .utility) {
            var insertedCount = 0

            do {
                // Recordings from now on record their own stats; skipping them avoids counting one twice.
                let startedAt = Date()
                var idDescriptor = FetchDescriptor<SessionMetric>()
                idDescriptor.propertiesToFetch = [\.transcriptionId]
                let existingIds = Set(try ModelContext(modelContainer).fetch(idDescriptor).map(\.transcriptionId))

                // In batches, with a fresh context each, so a long history isn't held in memory.
                let batchSize = 500
                var offset = 0
                while true {
                    let context = ModelContext(modelContainer)
                    var descriptor = FetchDescriptor<Transcription>(
                        predicate: #Predicate<Transcription> {
                            $0.transcriptionStatus == "completed" && $0.timestamp < startedAt
                        },
                        sortBy: [SortDescriptor(\.timestamp)]
                    )
                    descriptor.fetchLimit = batchSize
                    descriptor.fetchOffset = offset
                    let batch = try context.fetch(descriptor)

                    for transcription in batch
                    where !existingIds.contains(transcription.id) && Self.isDictation(transcription) {
                        context.insert(Self.makeSessionMetric(from: transcription))
                        insertedCount += 1
                    }
                    if context.hasChanges {
                        try context.save()
                    }

                    if batch.count < batchSize { break }
                    offset += batch.count
                }

                UserDefaults.standard.set(true, forKey: completionKey)
                logger.notice(
                    "Completed stats migration with \(insertedCount, privacy: .public) inserted session metric(s)")
            } catch {
                logger.error("Stats migration failed: \(error, privacy: .public)")
            }

            await MainActor.run {
                SessionMetricMigrationService.shared.isStatsMigrationRunning = false
                DashboardStatsCache.statsDidChange()
            }
        }
    }

    /// Copies past failed and canceled recordings into the stats store, once.
    @discardableResult
    func runOutcomeBackfillIfNeeded(modelContainer: ModelContainer) -> Task<Void, Never>? {
        guard !UserDefaults.standard.bool(forKey: outcomeBackfillCompletionKey), !isOutcomeBackfillRunning else {
            return nil
        }
        isOutcomeBackfillRunning = true

        let logger = self.logger
        let completionKey = self.outcomeBackfillCompletionKey

        return Task.detached(priority: .utility) {
            do {
                let context = ModelContext(modelContainer)
                var descriptor = FetchDescriptor<Transcription>(
                    predicate: #Predicate<Transcription> {
                        $0.transcriptionStatus == "failed" || $0.transcriptionStatus == "canceled"
                    }
                )
                descriptor.propertiesToFetch = [\.id, \.timestamp, \.transcriptionStatus]
                var insertedCount = 0
                for transcription in try context.fetch(descriptor) {
                    guard let status = transcription.transcriptionStatus.flatMap(TranscriptionStatus.init(rawValue:))
                    else { continue }
                    // Checked per row, so a failure recorded live meanwhile isn't copied twice. Failures are few.
                    let transcriptionId = transcription.id
                    let existing = FetchDescriptor<RecordingOutcome>(
                        predicate: #Predicate { $0.transcriptionId == transcriptionId })
                    guard try context.fetchCount(existing) == 0 else { continue }
                    context.insert(
                        RecordingOutcome(
                            transcriptionId: transcription.id, timestamp: transcription.timestamp, status: status))
                    insertedCount += 1
                }
                if context.hasChanges {
                    try context.save()
                }

                UserDefaults.standard.set(true, forKey: completionKey)
                logger.notice("Copied \(insertedCount, privacy: .public) recording outcome(s) into the stats store")
            } catch {
                logger.error("Recording outcome backfill failed: \(error, privacy: .public)")
            }

            await MainActor.run {
                SessionMetricMigrationService.shared.isOutcomeBackfillRunning = false
                DashboardStatsCache.statsDidChange()
            }
        }
    }

    @discardableResult
    func runEnhancementTokenBackfillIfNeeded(modelContainer: ModelContainer) -> Task<Void, Never>? {
        guard !UserDefaults.standard.bool(forKey: tokenBackfillCompletionKey), !isTokenBackfillRunning else {
            return nil
        }
        isTokenBackfillRunning = true

        let logger = self.logger
        let tokenBackfillCompletionKey = self.tokenBackfillCompletionKey

        return Task.detached(priority: .utility) {
            let backgroundContext = ModelContext(modelContainer)
            let batchSize = 500
            var updatedCount = 0

            do {
                let metricCount = try backgroundContext.fetchCount(FetchDescriptor<SessionMetric>())
                var offset = 0

                while offset < metricCount {
                    var descriptor = FetchDescriptor<SessionMetric>(
                        sortBy: [SortDescriptor(\SessionMetric.timestamp, order: .forward)]
                    )
                    descriptor.fetchLimit = batchSize
                    descriptor.fetchOffset = offset

                    let metrics = try backgroundContext.fetch(descriptor)
                    if metrics.isEmpty {
                        break
                    }

                    var batchUpdatedCount = 0
                    for metric in metrics {
                        guard Self.hasEnhancementModel(metric.aiEnhancementModelName),
                            let transcription = try Self.completedTranscription(
                                for: metric.transcriptionId,
                                in: backgroundContext
                            )
                        else {
                            continue
                        }

                        if Self.applyEnhancementTokenEstimate(to: metric, from: transcription) {
                            batchUpdatedCount += 1
                        }
                    }

                    if batchUpdatedCount > 0 {
                        updatedCount += batchUpdatedCount
                        try backgroundContext.save()
                    }

                    offset += metrics.count
                }

                UserDefaults.standard.set(true, forKey: tokenBackfillCompletionKey)
                logger.notice(
                    "Completed enhancement token backfill with \(updatedCount, privacy: .public) updated session metric(s)"
                )
            } catch {
                logger.error("Enhancement token backfill failed: \(error, privacy: .public)")
            }

            await MainActor.run {
                SessionMetricMigrationService.shared.isTokenBackfillRunning = false
                // The backfill edits existing sessions, which the reused totals can't see.
                DashboardStatsCache.statsDidChange(discardingTotals: true)
            }
        }
    }

    nonisolated private static func makeSessionMetric(from transcription: Transcription) -> SessionMetric {
        let enhancementDuration = positiveDuration(transcription.enhancementDuration)
        let audioDuration = max(transcription.duration, 0)
        let transcriptionDuration = positiveDuration(transcription.transcriptionDuration)
        let speedFactor = transcriptionDuration.flatMap { duration in
            audioDuration > 0 ? audioDuration / duration : nil
        }
        let enhancementTokenEstimate = EnhancementTokenEstimate.estimate(from: transcription)

        return SessionMetric(
            transcriptionId: transcription.id,
            timestamp: transcription.timestamp,
            source: "recorder",
            wordCount: WordCounter.count(in: textForCounting(from: transcription)),
            audioDuration: audioDuration,
            transcriptionModelName: transcription.transcriptionModelName,
            transcriptionDuration: transcriptionDuration,
            speedFactor: speedFactor,
            modeName: transcription.modeName,
            aiEnhancementModelName: transcription.aiEnhancementModelName,
            enhancementDuration: enhancementDuration,
            enhancementEstimatedTokenCount: enhancementTokenEstimate?.tokenCount
        )
    }

    nonisolated private static func completedTranscription(
        for transcriptionId: UUID,
        in context: ModelContext
    ) throws -> Transcription? {
        var descriptor = FetchDescriptor<Transcription>(
            predicate: #Predicate<Transcription> { transcription in
                transcription.id == transcriptionId && transcription.transcriptionStatus == "completed"
            }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    nonisolated private static func applyEnhancementTokenEstimate(
        to metric: SessionMetric,
        from transcription: Transcription
    ) -> Bool {
        guard let estimate = EnhancementTokenEstimate.estimate(from: transcription) else {
            return false
        }

        var didUpdate = false
        if metric.enhancementEstimatedTokenCount != estimate.tokenCount {
            metric.enhancementEstimatedTokenCount = estimate.tokenCount
            didUpdate = true
        }

        return didUpdate
    }

    nonisolated private static func hasEnhancementModel(_ modelName: String?) -> Bool {
        guard let modelName else {
            return false
        }

        return !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    nonisolated private static func textForCounting(from transcription: Transcription) -> String {
        if let enhancedText = transcription.enhancedText,
            transcription.enhancementDuration != nil,
            !enhancedText.isEmpty
        {
            return enhancedText
        }

        return transcription.text
    }

    /// Imported files, re-transcriptions and typed chats aren't dictations.
    nonisolated private static func isDictation(_ transcription: Transcription) -> Bool {
        if let fileName = transcription.audioFileURL.flatMap(URL.init(string:))?.lastPathComponent,
            fileName.hasPrefix("transcribed_") || fileName.hasPrefix("retranscribed_")
        {
            return false
        }
        return transcription.audioFileURL != nil || transcription.duration > 0
    }

    nonisolated private static func positiveDuration(_ duration: TimeInterval?) -> TimeInterval? {
        duration.flatMap { $0 > 0 ? $0 : nil }
    }
}

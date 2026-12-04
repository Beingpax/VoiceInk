import Foundation
import OSLog
import SwiftData

enum SessionMetricRecorder {
    /// The app a dictation was pasted into. Only its identifier and name are kept.
    struct TargetApp: Equatable, Sendable {
        let bundleID: String
        let name: String
    }

    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "SessionMetricRecorder")
    private static let source = "recorder"

    @discardableResult
    static func recordRecorderSession(
        transcription: Transcription,
        model: (any TranscriptionModel)?,
        in modelContext: ModelContext,
        timestamp: Date = Date(),
        targetApp: TargetApp? = nil
    ) throws -> Bool {
        guard transcription.transcriptionStatus == TranscriptionStatus.completed.rawValue else {
            return false
        }

        let transcriptionId = transcription.id
        let descriptor = FetchDescriptor<SessionMetric>(
            predicate: #Predicate<SessionMetric> { metric in
                metric.transcriptionId == transcriptionId
            }
        )

        if try modelContext.fetchCount(descriptor) > 0 {
            return false
        }

        let textForCounting = finalTextForCounting(from: transcription)
        let wordCount = WordCounter.count(in: textForCounting)
        let audioDuration = max(transcription.duration, 0)
        let transcriptionDuration = transcription.transcriptionDuration.flatMap { $0 > 0 ? $0 : nil }
        let speedFactor = transcriptionDuration.flatMap { duration in
            audioDuration > 0 ? audioDuration / duration : nil
        }

        let enhancementDuration = transcription.enhancementDuration.flatMap { $0 > 0 ? $0 : nil }
        let enhancementTokenEstimate = EnhancementTokenEstimate.estimate(from: transcription)

        let metric = SessionMetric(
            transcriptionId: transcription.id,
            timestamp: timestamp,
            source: source,
            wordCount: wordCount,
            audioDuration: audioDuration,
            transcriptionModelName: transcription.transcriptionModelName ?? model?.displayName,
            transcriptionDuration: transcriptionDuration,
            speedFactor: speedFactor,
            modeName: transcription.modeName,
            aiEnhancementModelName: transcription.aiEnhancementModelName,
            enhancementDuration: enhancementDuration,
            enhancementEstimatedTokenCount: enhancementTokenEstimate?.tokenCount,
            targetAppBundleID: targetApp?.bundleID,
            targetAppName: targetApp?.name
        )

        modelContext.insert(metric)
        logger.notice("Recorded session metric for transcription \(transcriptionId.uuidString, privacy: .public)")
        return true
    }

    /// Records a failed or canceled recording once; call before saving the context.
    static func recordOutcome(of transcription: Transcription, in modelContext: ModelContext) {
        guard let status = transcription.transcriptionStatus.flatMap(TranscriptionStatus.init(rawValue:)),
            status == .failed || status == .canceled
        else { return }

        let transcriptionId = transcription.id
        let existing = FetchDescriptor<RecordingOutcome>(predicate: #Predicate { $0.transcriptionId == transcriptionId })
        guard ((try? modelContext.fetchCount(existing)) ?? 0) == 0 else { return }
        modelContext.insert(
            RecordingOutcome(transcriptionId: transcriptionId, timestamp: transcription.timestamp, status: status))
    }

    /// Matches a session's stats to its text after it's enhanced again in History.
    @discardableResult
    static func updateAfterReEnhancement(of transcription: Transcription, in modelContext: ModelContext) throws -> Bool {
        let transcriptionId = transcription.id
        var descriptor = FetchDescriptor<SessionMetric>(
            predicate: #Predicate { $0.transcriptionId == transcriptionId }
        )
        descriptor.fetchLimit = 1
        guard let metric = try modelContext.fetch(descriptor).first else { return false }

        metric.wordCount = WordCounter.count(in: finalTextForCounting(from: transcription))
        metric.aiEnhancementModelName = transcription.aiEnhancementModelName
        metric.enhancementDuration = transcription.enhancementDuration.flatMap { $0 > 0 ? $0 : nil }
        metric.enhancementEstimatedTokenCount = EnhancementTokenEstimate.estimate(from: transcription)?.tokenCount
        return true
    }

    /// The final text: the AI output when there is one, else the transcript.
    static func finalTextForCounting(from transcription: Transcription) -> String {
        if let enhancedText = transcription.enhancedText,
            transcription.enhancementDuration != nil,
            !enhancedText.isEmpty
        {
            return enhancedText
        }

        return transcription.text
    }
}

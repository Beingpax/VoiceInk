import Foundation
import SwiftData

@Model
final class SessionMetric {
    // Speeds up the Insights load and the lookup before every insert.
    #Index<SessionMetric>([\.timestamp], [\.transcriptionId])

    var id: UUID = UUID()
    var transcriptionId: UUID = UUID()
    // Indexes don't change the version hash, so this hash triggers the migration that adds them.
    // Only change it again if the indexes change.
    @Attribute(hashModifier: "indexed-v1")
    var timestamp: Date = Date()
    var source: String?
    var wordCount: Int = 0
    var audioDuration: TimeInterval = 0
    var transcriptionModelName: String?
    var transcriptionDuration: TimeInterval?
    var speedFactor: Double?
    @Attribute(originalName: "powerModeName")
    var modeName: String?
    var aiEnhancementModelName: String?
    var enhancementDuration: TimeInterval?
    var enhancementEstimatedTokenCount: Int?
    /// The app the text was pasted into. Optional so existing stores upgrade automatically.
    var targetAppBundleID: String?
    var targetAppName: String?

    init(
        transcriptionId: UUID,
        timestamp: Date = Date(),
        source: String? = "recorder",
        wordCount: Int,
        audioDuration: TimeInterval,
        transcriptionModelName: String?,
        transcriptionDuration: TimeInterval?,
        speedFactor: Double?,
        modeName: String?,
        aiEnhancementModelName: String?,
        enhancementDuration: TimeInterval?,
        enhancementEstimatedTokenCount: Int? = nil,
        targetAppBundleID: String? = nil,
        targetAppName: String? = nil
    ) {
        self.id = UUID()
        self.transcriptionId = transcriptionId
        self.timestamp = timestamp
        self.source = source
        self.wordCount = wordCount
        self.audioDuration = audioDuration
        self.transcriptionModelName = transcriptionModelName
        self.transcriptionDuration = transcriptionDuration
        self.speedFactor = speedFactor
        self.modeName = modeName
        self.aiEnhancementModelName = aiEnhancementModelName
        self.enhancementDuration = enhancementDuration
        self.enhancementEstimatedTokenCount = enhancementEstimatedTokenCount
        self.targetAppBundleID = targetAppBundleID
        self.targetAppName = targetAppName
    }
}

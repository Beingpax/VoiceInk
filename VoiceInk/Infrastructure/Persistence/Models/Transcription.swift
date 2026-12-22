import Foundation
import SwiftData

enum TranscriptionStatus: String, Codable {
    case pending
    case completed
    case failed
    case canceled
}

@Model
final class Transcription {
    #Index<Transcription>([\.timestamp, \.id])

    static let canceledTranscriptionText = "The transcription was canceled."

    var id: UUID = UUID()
    /// The transcript after filtering, vocabulary, formatting and word replacements.
    var text: String = ""
    /// The model's raw output; nil when processing changed nothing or for older transcriptions.
    var rawText: String?
    var enhancedText: String?
    // Index declarations alone do not trigger migration of existing SwiftData stores.
    @Attribute(hashModifier: "historyCompositeIndex")
    var timestamp: Date = Date()
    var duration: TimeInterval = 0
    var audioFileURL: String?
    var transcriptionModelName: String?
    var aiEnhancementModelName: String?
    var promptName: String?
    var transcriptionDuration: TimeInterval?
    var enhancementDuration: TimeInterval?
    var aiRequestSystemMessage: String?
    var aiRequestUserMessage: String?
    @Attribute(originalName: "powerModeName")
    var modeName: String?
    @Attribute(originalName: "powerModeEmoji")
    var modeEmoji: String?
    var transcriptionStatus: String?
    /// Dictated without processing: the text is the trimmed transcript, without cleanup, replacements or enhancement.
    var isRawDictation: Bool = false

    init(
        text: String,
        rawText: String? = nil,
        duration: TimeInterval,
        enhancedText: String? = nil,
        audioFileURL: String? = nil,
        transcriptionModelName: String? = nil,
        aiEnhancementModelName: String? = nil,
        promptName: String? = nil,
        transcriptionDuration: TimeInterval? = nil,
        enhancementDuration: TimeInterval? = nil,
        aiRequestSystemMessage: String? = nil,
        aiRequestUserMessage: String? = nil,
        modeName: String? = nil,
        modeEmoji: String? = nil,
        transcriptionStatus: TranscriptionStatus = .pending,
        isRawDictation: Bool = false
    ) {
        self.id = UUID()
        self.text = text
        self.rawText = Self.storedRawText(rawText, processedText: text)
        self.enhancedText = enhancedText
        self.timestamp = Date()
        self.duration = duration
        self.audioFileURL = audioFileURL
        self.transcriptionModelName = transcriptionModelName
        self.aiEnhancementModelName = aiEnhancementModelName
        self.promptName = promptName
        self.transcriptionDuration = transcriptionDuration
        self.enhancementDuration = enhancementDuration
        self.aiRequestSystemMessage = aiRequestSystemMessage
        self.aiRequestUserMessage = aiRequestUserMessage
        self.modeName = modeName
        self.modeEmoji = modeEmoji
        self.transcriptionStatus = transcriptionStatus.rawValue
        self.isRawDictation = isRawDictation
    }

    /// The model output worth keeping beside `processedText`: nil when processing left it as is.
    static func storedRawText(_ rawText: String?, processedText: String) -> String? {
        guard let rawText, rawText != processedText else { return nil }
        return rawText
    }

    func markAsCanceledTranscription(
        duration: TimeInterval? = nil,
        modelName: String? = nil
    ) {
        text = Self.canceledTranscriptionText
        rawText = nil
        enhancedText = nil
        transcriptionStatus = TranscriptionStatus.canceled.rawValue
        if let duration {
            self.duration = duration
        }
        if let modelName {
            transcriptionModelName = modelName
        }
        // Keep enhancement metadata when cancellation happens after an AI attempt.
        transcriptionDuration = nil
        aiRequestSystemMessage = nil
        aiRequestUserMessage = nil
    }
}

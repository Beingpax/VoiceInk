import Foundation
import SwiftData

/// A failed or canceled recording, kept with the stats so deleting history doesn't change the counts.
@Model
final class RecordingOutcome {
    #Index<RecordingOutcome>([\.timestamp], [\.transcriptionId])

    var id: UUID = UUID()
    var transcriptionId: UUID = UUID()
    var timestamp: Date = Date()
    var status: String = ""

    init(transcriptionId: UUID, timestamp: Date, status: TranscriptionStatus) {
        self.id = UUID()
        self.transcriptionId = transcriptionId
        self.timestamp = timestamp
        self.status = status.rawValue
    }
}

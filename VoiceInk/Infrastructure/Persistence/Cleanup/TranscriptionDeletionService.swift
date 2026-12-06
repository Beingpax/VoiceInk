import Foundation
import OSLog
import SwiftData

/// Deletes transcriptions and their recordings. The deletion is saved before any audio is removed,
/// so a failed save never leaves a transcription pointing at a missing recording. Only regular files
/// inside the Recordings directory are removed.
struct TranscriptionDeletionService {
    private let recordingsDirectory: URL
    private let saveChanges: (ModelContext) throws -> Void
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscriptionDeletionService")

    init(
        recordingsDirectory: URL = AppDirectories.recordings,
        saveChanges: @escaping (ModelContext) throws -> Void = { try $0.save() }
    ) {
        self.recordingsDirectory = recordingsDirectory
        self.saveChanges = saveChanges
    }

    func delete(_ transcriptions: [Transcription], from modelContext: ModelContext) throws {
        guard !transcriptions.isEmpty else { return }

        let audioURLs = transcriptions.compactMap { $0.audioFileURL.flatMap(Self.fileURL(from:)) }
        transcriptions.forEach(modelContext.delete)
        try saveChanges(modelContext)

        for url in audioURLs {
            removeRecording(at: url)
        }
    }

    private func removeRecording(at url: URL) {
        guard isInsideRecordingsDirectory(url) else {
            logger.warning("Kept audio outside the Recordings directory: \(url.path, privacy: .private)")
            return
        }

        do {
            let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard properties.isRegularFile == true, properties.isSymbolicLink == false else { return }
            try FileManager.default.removeItem(at: url)
        } catch {
            logger.error("Failed to delete audio file: \(error, privacy: .public)")
        }
    }

    private func isInsideRecordingsDirectory(_ url: URL) -> Bool {
        let root = recordingsDirectory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let candidate = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return candidate.count > root.count && candidate.starts(with: root)
    }

    static func fileURL(from storedValue: String) -> URL? {
        if let url = URL(string: storedValue), url.isFileURL {
            return url
        }
        return storedValue.hasPrefix("/") ? URL(fileURLWithPath: storedValue) : nil
    }
}

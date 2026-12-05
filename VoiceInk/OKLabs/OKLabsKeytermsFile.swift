import Foundation
import os

/// Reads `oklabs.keytermsFile` for every recording, so edits apply without a relaunch.
enum OKLabsKeytermsFile {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "OKLabsKeyterms")

    /// File terms in file order, or none when unset or unreadable (logged).
    static func terms() -> [String] {
        guard let path = OKLabsSettings.keytermsFile else { return [] }
        do {
            return try Keyterms.load(path: path)
        } catch {
            logger.error("Keyterms file \(path, privacy: .public) unreadable: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }
}

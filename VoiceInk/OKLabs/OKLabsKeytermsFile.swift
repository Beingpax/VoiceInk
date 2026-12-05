import Foundation
import SwiftData
import os
#if canImport(ScribeCore)
import ScribeCore
#endif

/// Imports the legacy file into the dictionary once, leaving the file intact for rollback.
@MainActor
enum OKLabsKeytermsFile {
    private static let importedKey = "oklabs.didImportLegacyKeyterms"
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "OKLabsKeyterms")

    static func importIfNeeded(context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: importedKey),
            !context.container.configurations.contains(where: \.isStoredInMemoryOnly),
            let path = defaults.string(forKey: OKLabsSettings.Key.keytermsFile)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty
        else { return }

        do {
            let fileTerms = try Keyterms.load(path: path)
            let existing = try context.fetch(FetchDescriptor<VocabularyWord>())
            let saved = RecordingVocabulary(savedTerms: existing.map(\.word)).savedTerms
            let merged = RecordingVocabulary(savedTerms: saved + fileTerms).savedTerms
            let additions = merged.dropFirst(saved.count)

            for term in additions {
                context.insert(VocabularyWord(word: term))
            }
            try context.save()
            defaults.set(true, forKey: importedKey)
            logger.notice("Imported \(additions.count) legacy keyterms into Vocabulary")
        } catch {
            context.rollback()
            logger.error("Legacy keyterms import failed: \(error.localizedDescription, privacy: .private)")
        }
    }
}

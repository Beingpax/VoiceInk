import Foundation
import SwiftData

@MainActor
final class CustomVocabularyService {
    static let shared = CustomVocabularyService()

    private init() {}

    func loadSavedVocabulary(from context: ModelContext) -> RecordingVocabulary {
        let words = (try? context.fetch(FetchDescriptor<VocabularyWord>())) ?? []
        return Self.snapshot(terms: words.map(\.word))
    }

    static func snapshot(terms: [String]) -> RecordingVocabulary {
        RecordingVocabulary(savedTerms: terms.sorted())
    }
}

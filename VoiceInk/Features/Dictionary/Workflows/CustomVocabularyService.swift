import Foundation
import SwiftData

@MainActor
final class CustomVocabularyService {
    static let shared = CustomVocabularyService()

    private init() {}

    func loadSavedVocabulary(from context: ModelContext) -> RecordingVocabulary {
        // Newest first: providers that cap the term list keep the words the user added last.
        let descriptor = FetchDescriptor<VocabularyWord>(sortBy: [
            SortDescriptor(\VocabularyWord.dateAdded, order: .reverse),
            SortDescriptor(\VocabularyWord.word),
        ])
        let words = (try? context.fetch(descriptor)) ?? []
        return RecordingVocabulary(savedTerms: words.map(\.word))
    }
}

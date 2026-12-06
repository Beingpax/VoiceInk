import Foundation
import SwiftData
import Testing
@testable import VoiceInk

@MainActor
struct CustomVocabularyServiceTests {
    @Test func savedTermsAreNewestFirstWithAlphabeticalTies() throws {
        let container = try ModelContainer(
            for: VocabularyWord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)
        context.insert(VocabularyWord(word: "Aardvark", dateAdded: older))
        context.insert(VocabularyWord(word: "Zephyr", dateAdded: newer))
        context.insert(VocabularyWord(word: "Mango", dateAdded: newer))

        let vocabulary = CustomVocabularyService.shared.loadSavedVocabulary(from: context)

        #expect(vocabulary.terms == ["Mango", "Zephyr", "Aardvark"])
    }
}

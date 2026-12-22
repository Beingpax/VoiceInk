import Foundation
import SwiftData

@MainActor
final class CustomVocabularyService {
    static let shared = CustomVocabularyService()

    private init() {}

    func loadSavedVocabulary(from context: ModelContext) -> RecordingVocabulary {
        // Newest first, so caps keep recent words.
        let descriptor = FetchDescriptor<VocabularyWord>(
            sortBy: [SortDescriptor(\VocabularyWord.dateAdded, order: .reverse), SortDescriptor(\VocabularyWord.word)]
        )
        let words = (try? context.fetch(descriptor)) ?? []
        let sections = words.contains { $0.sectionID != nil }
            ? (try? context.fetch(FetchDescriptor<VocabularySection>())) ?? []
            : []
        return RecordingVocabulary(
            savedTerms: words.map(\.word),
            sectionedPrompt: Self.sectionedPrompt(words: words, sections: sections),
            soundsLike: words.map { (term: $0.word, spellings: $0.soundsLike) }
        )
    }

    func getCustomVocabulary(from context: ModelContext) -> String {
        let descriptor = FetchDescriptor<VocabularyWord>(sortBy: [SortDescriptor(\VocabularyWord.word)])
        guard let words = try? context.fetch(descriptor), !words.isEmpty else {
            return ""
        }
        let sections = (try? context.fetch(FetchDescriptor<VocabularySection>())) ?? []
        return Self.format(words: words, sections: sections)
    }

    nonisolated static func format(words: [VocabularyWord], sections: [VocabularySection]) -> String {
        if let sectioned = sectionedPrompt(words: words, sections: sections) {
            return escapePromptDelimiters(sectioned)
        }
        let terms = sortedTerms(words).map(\.entry)
        guard !terms.isEmpty else { return "" }
        return escapePromptDelimiters("Important Vocabulary: \(terms.joined(separator: ", "))")
    }

    /// Grouped prompt for vocabulary assigned to existing sections; nil when no section has terms.
    nonisolated static func sectionedPrompt(words: [VocabularyWord], sections: [VocabularySection]) -> String? {
        let sortedWords = sortedTerms(words)
        guard !sortedWords.isEmpty else { return nil }

        let sectionByID = sections.reduce(into: [UUID: VocabularySection]()) { result, section in
            result[section.id] = section
        }
        let ungrouped = sortedWords.filter { word in
            guard let id = word.sectionID else { return true }
            return sectionByID[id] == nil
        }.map(\.entry)
        let groups = sections.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .compactMap { section -> String? in
                let terms = sortedWords.filter { $0.sectionID == section.id }.map(\.entry)
                guard !terms.isEmpty else { return nil }
                let name = section.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                let description = section.sectionDescription.split(whereSeparator: \.isWhitespace)
                    .joined(separator: " ")
                let heading = description.isEmpty ? name : "\(name) — \(description)"
                return "\(heading): \(terms.joined(separator: ", "))"
            }

        guard !groups.isEmpty else { return nil }
        let ungroupedLine = ungrouped.isEmpty ? [] : ["Other terms: \(ungrouped.joined(separator: ", "))"]
        return (["Important Vocabulary:"] + ungroupedLine + groups).joined(separator: "\n")
    }

    nonisolated static func escapePromptDelimiters(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private nonisolated static func sortedTerms(
        _ words: [VocabularyWord]
    ) -> [(term: String, sectionID: UUID?, entry: String)] {
        words.map { word in
            let term = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
            let entry = VocabularySoundsLike.promptEntry(term: term, spellings: word.soundsLike)
            return (term: term, sectionID: word.sectionID, entry: entry)
        }
        .filter { !$0.term.isEmpty }
        .sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
    }
}

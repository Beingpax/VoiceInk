import Foundation
import NaturalLanguage

/// The system English word list, used to tell misheard spellings apart from real words.
final class EnglishLexicon: @unchecked Sendable {
    static let shared = EnglishLexicon()

    private let lock = NSLock()
    private var embedding: NLEmbedding?
    private var isLoaded = false

    /// Loads the word list ahead of the first correction.
    func prepare() {
        lock.lock()
        defer { lock.unlock() }
        load()
    }

    /// Returns nil when the system word list is unavailable.
    func contains(_ word: String) -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        load()
        guard let embedding else { return nil }
        return embedding.contains(word)
    }

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        embedding = NLEmbedding.wordEmbedding(for: .english)
    }
}

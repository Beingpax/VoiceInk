import Foundation

/// Limits for each outbound Scribe request. Realtime counts Unicode scalars across all terms.
/// Batch and the upstream realtime client retain LLMkit's per-entry checks.
public struct ScribeKeytermLimits: Sendable {
    public static let realtime = Self(maxTerms: 100, maxTotalCharacters: 1_000)
    public static let upstreamRealtime = Self(maxTerms: 50, maxTermCharacters: 20)
    public static let batch = Self(maxTerms: 1_000, maxTermCharacters: 50, maxWordsPerTerm: 5)

    public let maxTerms: Int
    public let maxTotalCharacters: Int?
    public let maxTermCharacters: Int?
    public let maxWordsPerTerm: Int?

    private init(maxTerms: Int, maxTotalCharacters: Int? = nil, maxTermCharacters: Int? = nil, maxWordsPerTerm: Int? = nil) {
        self.maxTerms = maxTerms
        self.maxTotalCharacters = maxTotalCharacters
        self.maxTermCharacters = maxTermCharacters
        self.maxWordsPerTerm = maxWordsPerTerm
    }
}

/// Selected keyterms and the reasons other entries were skipped.
public struct KeytermSelection: Equatable, Sendable {
    public init() {}

    public var terms: [String] = []
    public var characterCount = 0
    /// Too long to fit even in an otherwise empty request, or too many words for batch.
    public var tooLong: [String] = []
    /// Contains one of `<>{}[]\`, which the realtime endpoint rejects.
    public var unsupported: [String] = []
    /// Case-insensitive duplicates of an earlier term.
    public var duplicates: [String] = []
    /// Valid terms that exceed the remaining count or character budget.
    public var overLimit: [String] = []

    public var droppedCount: Int { tooLong.count + unsupported.count + overLimit.count }

    /// One line for the log; empty when nothing was dropped.
    public var dropSummary: String {
        var parts: [String] = []
        if !tooLong.isEmpty { parts.append("too long: \(tooLong.count)") }
        if !unsupported.isEmpty { parts.append("unsupported characters: \(unsupported.count)") }
        if !overLimit.isEmpty { parts.append("over the request limit: \(overLimit.count)") }
        return parts.joined(separator: "; ")
    }
}

public enum Keyterms {
    public static let unsupportedCharacters: Set<Character> = Set("<>{}[]\\")

    public enum ParseError: Error, Equatable, LocalizedError {
        case notAStringArray(String)
        public var errorDescription: String? {
            switch self {
            case .notAStringArray(let detail): return "keyterms file is not a JSON array of strings: \(detail)"
            }
        }
    }

    /// A JSON array of strings, or one term per line with `#` comment lines.
    public static func parse(_ contents: String) throws -> [String] {
        let trimmed = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") {
            guard let data = trimmed.data(using: .utf8) else { throw ParseError.notAStringArray("not UTF-8") }
            do {
                return try JSONDecoder().decode([String].self, from: data)
            } catch {
                throw ParseError.notAStringArray(error.localizedDescription)
            }
        }
        return contents
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// Select valid terms in priority order, allowing later short terms to use any remaining space.
    public static func limit(_ raw: [String], limits: ScribeKeytermLimits = .realtime) -> KeytermSelection {
        var selection = KeytermSelection()
        var seen = Set<String>()
        for candidate in raw {
            let term = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            let key = term.lowercased()
            guard !seen.contains(key) else {
                selection.duplicates.append(term)
                continue
            }
            seen.insert(key)
            let characterCount = limits.maxTotalCharacters == nil ? term.count : term.unicodeScalars.count
            let termLimit = limits.maxTermCharacters ?? limits.maxTotalCharacters ?? Int.max
            let tooManyWords = limits.maxWordsPerTerm.map {
                term.split(whereSeparator: { $0.isWhitespace }).count > $0
            } ?? false
            if characterCount > termLimit || tooManyWords {
                selection.tooLong.append(term)
                continue
            }
            if term.contains(where: { unsupportedCharacters.contains($0) }) {
                selection.unsupported.append(term)
                continue
            }
            if selection.terms.count >= limits.maxTerms
                || selection.characterCount + characterCount > (limits.maxTotalCharacters ?? Int.max) {
                selection.overLimit.append(term)
                continue
            }
            selection.terms.append(term)
            selection.characterCount += characterCount
        }
        return selection
    }

    /// Reads a keyterms file. `~` is expanded.
    public static func load(path: String) throws -> [String] {
        let expanded = (path as NSString).expandingTildeInPath
        let contents = try String(contentsOfFile: expanded, encoding: .utf8)
        return try parse(contents)
    }

    /// File terms first (file order), then the rest, deduplicated and limited.
    public static func merge(fileTerms: [String], otherTerms: [String]) -> KeytermSelection {
        limit(fileTerms + otherTerms)
    }
}

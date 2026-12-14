import Foundation

public enum TranscriptionTextFilter {
    private static let hallucinationPatterns = [
        #"\[.*?\]"#,  // []
        #"\(.*?\)"#,  // ()
        #"\{.*?\}"#,  // {}
    ]

    public static func filter(_ text: String, fillerWords: [String],
                              protecting: ((String) -> IndexSet)? = nil) -> String {
        var filteredText = text

        // Remove <TAG>...</TAG> blocks
        let tagBlockPattern = #"<([A-Za-z][A-Za-z0-9:_-]*)[^>]*>[\s\S]*?</\1>"#
        if let regex = try? NSRegularExpression(pattern: tagBlockPattern) {
            let range = NSRange(filteredText.startIndex..., in: filteredText)
            filteredText = regex.stringByReplacingMatches(in: filteredText, options: [], range: range, withTemplate: "")
        }

        // Remove bracketed hallucinations
        for pattern in hallucinationPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(filteredText.startIndex..., in: filteredText)
                filteredText = regex.stringByReplacingMatches(
                    in: filteredText, options: [], range: range, withTemplate: "")
            }
        }

        // Remove configured filler words. An empty list is naturally a no-op.
        let protected = protecting?(filteredText) ?? []
        for fillerWord in fillerWords {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: fillerWord))\\b[,.]?"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(filteredText.startIndex..., in: filteredText)
                if protected.isEmpty {
                    filteredText = regex.stringByReplacingMatches(in: filteredText, range: range, withTemplate: "")
                } else {
                    // Preserve UTF-16 offsets across successive filler rules.
                    let matches = regex.matches(in: filteredText, range: range)
                    guard !matches.isEmpty else { continue }
                    let buffer = NSMutableString(string: filteredText)
                    for match in matches where !protected.intersects(integersIn: match.range.location..<NSMaxRange(match.range)) {
                        buffer.replaceCharacters(in: match.range, with: String(repeating: " ", count: match.range.length))
                    }
                    filteredText = buffer as String
                }
            }
        }

        // Clean whitespace
        filteredText = filteredText.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        filteredText = filteredText.trimmingCharacters(in: .whitespacesAndNewlines)

        return filteredText
    }
}

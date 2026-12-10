import Foundation

/// Filters `microphone` ("Me") segments that are acoustic echo of overlapping `system` audio.
///
/// Non-destructive: raw ASR segments in `MeetingSession` remain intact; callers apply this
/// filter when rendering or exporting a transcript.
public enum MeetingEchoFilter {
    /// Time tolerance (seconds) around a microphone segment when gathering overlapping system speech.
    /// Accounts for virtual audio routing latency (e.g. proxy output devices) and chunker boundaries.
    public static let overlapPadding: TimeInterval = 1.5

    /// Minimum fraction of microphone tokens that must match overlapping system speech for
    /// utterances of 3+ words to be classified as acoustic echo.
    public static let multiWordContainmentThreshold: Double = 0.60

    public static func visibleSegments(from segments: [MeetingTranscriptSegment]) -> [MeetingTranscriptSegment] {
        let systemSegments = segments.filter { $0.source == .system }
        guard !systemSegments.isEmpty else { return segments }
        let systemTokenized = systemSegments.map { ($0.range, tokenize($0.text)) }
        return segments.filter { segment in
            guard segment.source == .microphone else { return true }
            return !isEcho(segment, against: systemTokenized)
        }
    }

    public static func isEcho(
        _ segment: MeetingTranscriptSegment,
        against segments: [MeetingTranscriptSegment]
    ) -> Bool {
        guard segment.source == .microphone else { return false }
        let systemTokenized = segments
            .filter { $0.source == .system }
            .map { ($0.range, tokenize($0.text)) }
        return isEcho(segment, against: systemTokenized)
    }

    private static func isEcho(
        _ segment: MeetingTranscriptSegment,
        against systemSegments: [(MeetingTimeRange, [String])]
    ) -> Bool {
        let micTokens = tokenize(segment.text)
        guard !micTokens.isEmpty else { return false }

        let windowStart = segment.range.start - overlapPadding
        let windowEnd = segment.range.end + overlapPadding
        let overlapping = systemSegments.filter { range, tokens in
            !tokens.isEmpty && range.end >= windowStart && range.start <= windowEnd
        }
        guard !overlapping.isEmpty else { return false }

        var sysTokenSet = Set<String>()
        for (_, tokens) in overlapping {
            sysTokenSet.formUnion(tokens)
        }

        switch micTokens.count {
        case 1:
            // Never drop short backchannels ("yes", "okay", "да", "угу"); only suppress
            // single-word echoes when the word is long and distinctive.
            let word = micTokens[0]
            guard word.count >= 7 else { return false }
            return tokenMatches(word, in: sysTokenSet)

        case 2:
            // Require both words to appear close together in order in an overlapping system line.
            for (_, sysTokens) in overlapping {
                if orderedPairMatches(micTokens[0], micTokens[1], in: sysTokens, maxGap: 4) {
                    return true
                }
            }
            return false

        default:
            var matched = 0
            for token in micTokens {
                if tokenMatches(token, in: sysTokenSet) {
                    matched += 1
                }
            }
            return Double(matched) / Double(micTokens.count) >= multiWordContainmentThreshold
        }
    }

    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                tokens.append(current)
                current.removeAll(keepingCapacity: true)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    private static func tokenMatches(_ token: String, in set: Set<String>) -> Bool {
        if set.contains(token) { return true }
        guard token.count >= 5 else { return false }
        for candidate in set {
            if abs(candidate.count - token.count) <= 1, editDistanceAtMostOne(token, candidate) {
                return true
            }
        }
        return false
    }

    private static func orderedPairMatches(_ first: String, _ second: String, in tokens: [String], maxGap: Int) -> Bool {
        guard tokens.count >= 2 else { return false }
        for i in 0..<(tokens.count - 1) {
            guard singleTokenEqualOrFuzzy(first, tokens[i]) else { continue }
            let limit = min(tokens.count - 1, i + 1 + maxGap)
            for j in (i + 1)...limit {
                if singleTokenEqualOrFuzzy(second, tokens[j]) {
                    return true
                }
            }
        }
        return false
    }

    private static func singleTokenEqualOrFuzzy(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard a.count >= 5, abs(a.count - b.count) <= 1 else { return false }
        return editDistanceAtMostOne(a, b)
    }

    /// Returns true iff Levenshtein distance between `a` and `b` is <= 1.
    static func editDistanceAtMostOne(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let ca = Array(a)
        let cb = Array(b)
        let diff = abs(ca.count - cb.count)
        guard diff <= 1 else { return false }

        var i = 0
        var j = 0
        var edits = 0
        while i < ca.count && j < cb.count {
            if ca[i] == cb[j] {
                i += 1
                j += 1
            } else {
                edits += 1
                if edits > 1 { return false }
                if ca.count > cb.count {
                    i += 1
                } else if cb.count > ca.count {
                    j += 1
                } else {
                    i += 1
                    j += 1
                }
            }
        }
        if i < ca.count || j < cb.count {
            edits += 1
        }
        return edits <= 1
    }
}

import Foundation

enum CorrectionDiffEngine {
    static func replacementPair(from revision: AutoLearnRevision) -> (source: String, destination: String)? {
        let originalSegments = segments(in: revision.original)
        let correctedSegments = segments(in: revision.corrected)
        guard originalSegments.count <= AutoLearnLimits.maximumDiffSegments,
            correctedSegments.count <= AutoLearnLimits.maximumDiffSegments
        else { return nil }

        let hunks = segmentHunks(from: originalSegments, to: correctedSegments)
        guard hunks.count == 1, let hunk = hunks.first,
            hunk.originalRange.count <= AutoLearnLimits.maximumCandidateSegments,
            hunk.correctedRange.count <= AutoLearnLimits.maximumCandidateSegments,
            let source = fragment(from: revision.original, segments: originalSegments,
                segmentRange: hunk.originalRange),
            let destination = fragment(from: revision.corrected, segments: correctedSegments,
                segmentRange: hunk.correctedRange)
        else { return nil }

        return cleanedPair(source: source, destination: destination)
    }

    private struct TextSegment: Equatable {
        let text: String
        let range: Range<String.Index>
        let isBoundary: Bool

        static func == (lhs: TextSegment, rhs: TextSegment) -> Bool {
            lhs.text == rhs.text
        }
    }

    private struct SegmentHunk {
        let originalRange: Range<Int>
        let correctedRange: Range<Int>
    }

    private static let trailingSentencePunctuation: Set<Character> = [
        ".", ",", "!", "?", ";", ":", "…",
    ]
    private static let leadingWrappers: Set<Character> = [
        "\"", "“", "‘", "(", "[", "{",
    ]
    private static let structuralSeparators: Set<Character> = [
        ",", "!", "?", ";", ":", "…", "(", ")", "[", "]", "{", "}", "\"", "“", "”",
    ]

    static func candidates(from revision: AutoLearnRevision,
        usesAIReviewer: Bool = AutoLearnSettings.usesAIReviewer) -> [DetectedCorrectionCandidate] {
        let original = revision.original.precomposedStringWithCanonicalMapping
        let corrected = revision.corrected.precomposedStringWithCanonicalMapping
        guard original != corrected else { return [] }

        let originalSegments = segments(in: original)
        let correctedSegments = segments(in: corrected)
        guard originalSegments.count <= AutoLearnLimits.maximumDiffSegments,
            correctedSegments.count <= AutoLearnLimits.maximumDiffSegments
        else {
            return []
        }

        guard keepsMostWords(originalSegments: originalSegments, correctedSegments: correctedSegments)
        else { return [] }
        let hunks = segmentHunks(from: originalSegments, to: correctedSegments)
        var seen = Set<String>()
        var extracted: [(candidate: DetectedCorrectionCandidate, pair: (source: String, destination: String))] = []

        for (hunkIndex, hunk) in hunks.enumerated() {
            guard !hunk.originalRange.isEmpty,
                !hunk.correctedRange.isEmpty,
                hunk.originalRange.count <= AutoLearnLimits.maximumCandidateSegments,
                hunk.correctedRange.count <= AutoLearnLimits.maximumCandidateSegments
            else {
                continue
            }

            guard
                let source = fragment(
                    from: original,
                    segments: originalSegments,
                    segmentRange: hunk.originalRange
                ),
                let destination = fragment(
                    from: corrected,
                    segments: correctedSegments,
                    segmentRange: hunk.correctedRange
                ),
                let pair = cleanedPair(source: source, destination: destination)
            else {
                continue
            }

            let previousHunk = hunkIndex > 0 ? hunks[hunkIndex - 1] : nil
            let nextHunk = hunkIndex + 1 < hunks.count ? hunks[hunkIndex + 1] : nil
            let reviewOriginalRange = reviewRange(
                around: hunk.originalRange,
                lowerLimit: previousHunk?.originalRange.upperBound ?? originalSegments.startIndex,
                upperLimit: nextHunk?.originalRange.lowerBound ?? originalSegments.endIndex,
                segments: originalSegments
            )
            let reviewCorrectedRange = reviewRange(
                around: hunk.correctedRange,
                lowerLimit: previousHunk?.correctedRange.upperBound ?? correctedSegments.startIndex,
                upperLimit: nextHunk?.correctedRange.lowerBound ?? correctedSegments.endIndex,
                segments: correctedSegments
            )
            guard let originalSnippet = fragment(
                from: original,
                segments: originalSegments,
                segmentRange: reviewOriginalRange
            ),
                let correctedSnippet = fragment(
                    from: corrected,
                    segments: correctedSegments,
                    segmentRange: reviewCorrectedRange
                )
            else {
                continue
            }

            let eligible = usesAIReviewer
                ? AutoLearnLocalReviewPolicy.fitsLimits(source: pair.source, destination: pair.destination)
                : AutoLearnLocalReviewPolicy.accepts(source: pair.source, destination: pair.destination)
            guard pair.source != pair.destination, eligible,
                !pair.source.contains(","),
                pair.source.count <= AutoLearnLimits.maximumCandidateCharacters,
                pair.destination.count <= AutoLearnLimits.maximumCandidateCharacters,
                isWithinUnspacedPrivacyLimit(pair.source, pair.destination),
                !containsControlCharacter(pair.source),
                !containsControlCharacter(pair.destination)
            else {
                continue
            }

            let deduplicationKey = pair.source + "\u{0}" + pair.destination
            guard seen.insert(deduplicationKey).inserted else { continue }
            extracted.append((DetectedCorrectionCandidate(originalText: originalSnippet,
                correctedText: correctedSnippet), pair))
        }
        var results: [DetectedCorrectionCandidate] = []
        var destinations = Set<String>()
        for (candidate, pair) in extracted {
            if usesAIReviewer {
                results.append(candidate)
                continue
            }
            let key = WordReplacementVariants.destinationKey(for: pair.destination)
            if !destinations.contains(key) {
                guard destinations.count < AutoLearnLimits.maximumSuggestionsPerObservation else { continue }
                destinations.insert(key)
            }
            results.append(candidate)
        }
        return results
    }

    /// True while `corrected` can still be a correction of `original` rather than
    /// different text (a new message, a placeholder, a rewrite).
    static func keepsMostWords(original: String, corrected: String) -> Bool {
        keepsMostWords(
            originalSegments: segments(in: AutoLearnTextNormalizer.accessibilityComparable(original)),
            correctedSegments: segments(in: AutoLearnTextNormalizer.accessibilityComparable(corrected)))
    }

    /// A correction leaves at least half of the dictated words unchanged; anything
    /// else is a rewrite or a different message. Case-only changes count as unchanged.
    /// Unspaced scripts (Chinese, Japanese, Thai) have no word gaps, so only spaced words are counted.
    private static func keepsMostWords(originalSegments: [TextSegment], correctedSegments: [TextSegment]) -> Bool {
        func spacedWords(_ segments: [TextSegment]) -> [String] {
            segments.filter { !$0.isBoundary && !$0.text.unicodeScalars.contains(where: isCompactScriptScalar) }
                .map { $0.text.lowercased() }
        }
        let original = spacedWords(originalSegments)
        guard !original.isEmpty else { return true }
        let corrected = spacedWords(correctedSegments)
        let changedCount = corrected.difference(from: original).removals.count
        return changedCount * 2 <= original.count
    }

    private static func segments(in text: String) -> [TextSegment] {
        var results: [TextSegment] = []
        var segmentStart: String.Index?
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            if character.isWhitespace {
                if let start = segmentStart {
                    let range = start..<index
                    results.append(
                        TextSegment(text: String(text[range]), range: range, isBoundary: false)
                    )
                    segmentStart = nil
                }
            } else if isStructuralSeparator(at: index, in: text) {
                if let start = segmentStart {
                    let range = start..<index
                    results.append(
                        TextSegment(text: String(text[range]), range: range, isBoundary: false)
                    )
                    segmentStart = nil
                }

                let end = text.index(after: index)
                let range = index..<end
                results.append(
                    TextSegment(text: String(text[range]), range: range, isBoundary: true)
                )
            } else if segmentStart == nil {
                segmentStart = index
            }
            index = text.index(after: index)
        }

        if let start = segmentStart {
            let range = start..<text.endIndex
            results.append(
                TextSegment(text: String(text[range]), range: range, isBoundary: false)
            )
        }
        return results
    }

    private static func isStructuralSeparator(
        at index: String.Index,
        in text: String
    ) -> Bool {
        let character = text[index]
        if structuralSeparators.contains(character) { return true }

        if character == "." {
            let next = text.index(after: index)
            return next == text.endIndex || text[next].isWhitespace
        }

        if character == "'" || character == "’" || character == "‘" {
            guard index > text.startIndex else { return true }
            let previous = text.index(before: index)
            let next = text.index(after: index)
            guard next < text.endIndex else { return true }
            return text[previous].isWhitespace || text[next].isWhitespace
        }

        return false
    }

    private static func segmentHunks(
        from original: [TextSegment],
        to corrected: [TextSegment]
    ) -> [SegmentHunk] {
        let difference = corrected.difference(from: original)
        let removedOffsets = Set(difference.removals.compactMap { change -> Int? in
            guard case let .remove(offset, _, _) = change else { return nil }
            return offset
        })
        let insertedOffsets = Set(difference.insertions.compactMap { change -> Int? in
            guard case let .insert(offset, _, _) = change else { return nil }
            return offset
        })

        var hunks: [SegmentHunk] = []
        var originalIndex = 0
        var correctedIndex = 0
        var hunkStart: (original: Int, corrected: Int)?

        func finishHunk() {
            guard let hunkStart else { return }
            hunks.append(
                SegmentHunk(
                    originalRange: hunkStart.original..<originalIndex,
                    correctedRange: hunkStart.corrected..<correctedIndex
                ))
        }

        while originalIndex < original.count || correctedIndex < corrected.count {
            let originalWasRemoved = originalIndex < original.count
                && removedOffsets.contains(originalIndex)
            let correctedWasInserted = correctedIndex < corrected.count
                && insertedOffsets.contains(correctedIndex)
            let isUnchangedSegment = originalIndex < original.count
                && correctedIndex < corrected.count
                && !originalWasRemoved
                && !correctedWasInserted
                && original[originalIndex] == corrected[correctedIndex]

            if isUnchangedSegment {
                finishHunk()
                hunkStart = nil
                originalIndex += 1
                correctedIndex += 1
                continue
            }

            if hunkStart == nil {
                hunkStart = (originalIndex, correctedIndex)
            }

            var advanced = false
            if originalWasRemoved {
                originalIndex += 1
                advanced = true
            }
            if correctedWasInserted {
                correctedIndex += 1
                advanced = true
            }

            if !advanced {
                if originalIndex < original.count { originalIndex += 1 }
                if correctedIndex < corrected.count { correctedIndex += 1 }
            }
        }

        finishHunk()
        return hunks
    }

    private static func fragment(
        from text: String,
        segments: [TextSegment],
        segmentRange: Range<Int>
    ) -> String? {
        guard let firstIndex = segmentRange.first,
            let lastIndex = segmentRange.last,
            segments.indices.contains(firstIndex),
            segments.indices.contains(lastIndex)
        else {
            return nil
        }

        let range = segments[firstIndex].range.lowerBound..<segments[lastIndex].range.upperBound
        let value = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func reviewRange(
        around range: Range<Int>,
        lowerLimit: Int,
        upperLimit: Int,
        segments: [TextSegment]
    ) -> Range<Int> {
        var lowerBound = range.lowerBound
        var upperBound = range.upperBound
        var leadingCount = 0
        var trailingCount = 0

        while lowerBound > lowerLimit,
            leadingCount < AutoLearnLimits.reviewContextSegmentsPerSide
        {
            let candidate = lowerBound - 1
            guard !segments[candidate].isBoundary else { break }
            lowerBound = candidate
            leadingCount += 1
        }

        while upperBound < upperLimit,
            trailingCount < AutoLearnLimits.reviewContextSegmentsPerSide
        {
            guard !segments[upperBound].isBoundary else { break }
            upperBound += 1
            trailingCount += 1
        }

        return lowerBound..<upperBound
    }

    private static func cleanedPair(
        source: String,
        destination: String
    ) -> (source: String, destination: String)? {
        let sourceCharacters = cleanedEdgeCharacters(Array(source))
        let destinationCharacters = cleanedEdgeCharacters(Array(destination))

        let cleanedSource = String(sourceCharacters).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedDestination = String(destinationCharacters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedSource.isEmpty, !cleanedDestination.isEmpty else { return nil }
        return (cleanedSource, cleanedDestination)
    }

    private static func cleanedEdgeCharacters(_ characters: [Character]) -> [Character] {
        var result = characters
        while let first = result.first, leadingWrappers.contains(first) {
            result.removeFirst()
        }
        while let last = result.last, trailingSentencePunctuation.contains(last) {
            result.removeLast()
        }
        return result
    }

    private static func containsControlCharacter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.controlCharacters.contains(scalar)
        }
    }

    private static func isWithinUnspacedPrivacyLimit(
        _ source: String,
        _ destination: String
    ) -> Bool {
        guard !source.contains(where: { $0.isWhitespace }),
            !destination.contains(where: { $0.isWhitespace }),
            source.unicodeScalars.contains(where: { isCompactScriptScalar($0) })
                || destination.unicodeScalars.contains(where: { isCompactScriptScalar($0) })
        else {
            return true
        }

        return source.count <= AutoLearnLimits.maximumUnspacedCandidateCharacters
            && destination.count <= AutoLearnLimits.maximumUnspacedCandidateCharacters
    }

    private static func isCompactScriptScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E00...0x0EFF, // Thai and Lao
            0x1000...0x109F, // Myanmar
            0x1780...0x17FF, // Khmer
            0x1100...0x11FF, // Hangul Jamo
            0x3040...0x30FF, // Hiragana and Katakana
            0x3130...0x318F, // Hangul Compatibility Jamo
            0x3400...0x4DBF, // CJK Extension A
            0x4E00...0x9FFF, // CJK Unified Ideographs
            0xAC00...0xD7AF, // Hangul Syllables
            0x20000...0x2FA1F: // Additional CJK ideographs
            return true
        default:
            return false
        }
    }
}

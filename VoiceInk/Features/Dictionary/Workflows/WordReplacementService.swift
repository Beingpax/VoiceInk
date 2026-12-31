import Foundation
import SwiftData
import os

@MainActor
final class WordReplacementService {
    static let shared = WordReplacementService()

    private struct RuleRecord: Equatable {
        let id: UUID
        let originalText: String
        let replacementText: String
        let dateAdded: Date
    }

    private struct PreparedRule {
        let original: String
        let replacement: String
        let regex: NSRegularExpression?
    }

    private let logger = Logger(
        subsystem: "com.prakashjoshipax.voiceink",
        category: "WordReplacementService"
    )
    private var cachedRecords: [RuleRecord]?
    private var cachedRules: [PreparedRule] = []

    private init() {}

    func applyReplacements(to text: String, using context: ModelContext) -> String {
        // `isEnabled` is retained only for store and CloudKit compatibility.
        // Replacement rules are intentionally always active.
        let descriptor = FetchDescriptor<WordReplacement>()

        let replacements: [WordReplacement]
        do {
            replacements = try context.fetch(descriptor)
        } catch {
            logger.error("Could not load word replacements: \(error, privacy: .public)")
            return text
        }

        guard !replacements.isEmpty else {
            logger.debug("Word replacement skipped: no enabled rules")
            return text
        }

        logger.debug(
            "Starting word replacement with \(replacements.count, privacy: .public) enabled rule(s)"
        )

        let rules = preparedRules(from: replacements)

        logger.debug(
            "Prepared \(rules.count, privacy: .public) replacement variant(s)"
        )

        // Match every rule against the original text, longest trigger first, so no rule edits another's output.
        let source = text as NSString
        var edits: [(range: NSRange, replacement: String)] = []
        var matchedRuleCount = 0
        for rule in rules {
            let ranges = matchRanges(of: rule, in: source).filter { range in
                !edits.contains { NSIntersectionRange($0.range, range).length > 0 }
            }
            guard !ranges.isEmpty else { continue }

            logger.debug(
                "Applying word replacement \(rule.original, privacy: .private) -> \(rule.replacement, privacy: .private), matches=\(ranges.count, privacy: .public)"
            )
            edits += ranges.map { ($0, rule.replacement) }
            matchedRuleCount += 1
        }

        let output = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            output.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        let modifiedText = output as String

        logger.debug(
            "Finished word replacement: \(matchedRuleCount, privacy: .public) rule(s) matched; output changed=\(modifiedText != text, privacy: .public)"
        )

        return modifiedText
    }

    private func matchRanges(of rule: PreparedRule, in text: NSString) -> [NSRange] {
        let fullRange = NSRange(location: 0, length: text.length)
        if let regex = rule.regex {
            return regex.matches(in: text as String, range: fullRange).map(\.range)
        }

        var ranges: [NSRange] = []
        var searchRange = fullRange
        while true {
            let match = text.range(of: rule.original, options: .caseInsensitive, range: searchRange)
            guard match.location != NSNotFound, match.length > 0 else { return ranges }
            ranges.append(match)
            searchRange = NSRange(location: match.upperBound, length: text.length - match.upperBound)
        }
    }

    private func preparedRules(from replacements: [WordReplacement]) -> [PreparedRule] {
        let records = replacements
            .map {
                RuleRecord(
                    id: $0.id,
                    originalText: $0.originalText,
                    replacementText: $0.replacementText,
                    dateAdded: $0.dateAdded
                )
            }
            .sorted { $0.id.uuidString < $1.id.uuidString }

        if cachedRecords == records {
            return cachedRules
        }

        let sortedRules = records
            .flatMap { record in
                WordReplacementVariants.parse(record.originalText).map {
                    (
                        original: $0,
                        replacement: record.replacementText,
                        dateAdded: record.dateAdded,
                        id: record.id.uuidString
                    )
                }
            }
            .sorted {
                if $0.original.count != $1.original.count {
                    return $0.original.count > $1.original.count
                }
                let leftKey = WordReplacementVariants.key(for: $0.original)
                let rightKey = WordReplacementVariants.key(for: $1.original)
                if leftKey != rightKey {
                    return leftKey < rightKey
                }
                if $0.dateAdded != $1.dateAdded {
                    return $0.dateAdded < $1.dateAdded
                }
                return $0.id < $1.id
            }

        // Preserve every legacy rule. New dictionary mutations prevent source
        // conflicts, but older stores may contain multiple rules for a trigger.
        let prepared = sortedRules.compactMap { rule -> PreparedRule? in
            guard usesWordBoundaries(for: rule.original) else {
                return PreparedRule(original: rule.original, replacement: rule.replacement, regex: nil)
            }

            // Unicode-aware lookarounds treat punctuation as a boundary while
            // preventing matches inside larger words.
            do {
                let escaped = NSRegularExpression.escapedPattern(for: rule.original)
                let wordChar = "[[\\p{L}\\p{M}\\p{N}]-[\\p{scx=Han}\\p{scx=Hiragana}\\p{scx=Katakana}\\p{scx=Hangul}\\p{scx=Thai}]]"
                let pattern = "(?<!\(wordChar))\(escaped)(?!\(wordChar))"
                let regex = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
                return PreparedRule(original: rule.original, replacement: rule.replacement, regex: regex)
            } catch {
                logger.error(
                    "Could not build matcher for word replacement \(rule.original, privacy: .private): \(error, privacy: .public)"
                )
                return nil
            }
        }

        cachedRecords = records
        cachedRules = prepared
        logger.debug("Rebuilt cached word replacement plan with \(prepared.count, privacy: .public) rule(s)")
        return prepared
    }

    private func usesWordBoundaries(for text: String) -> Bool {
        // Returns false for languages without spaces (CJK, Thai), true for spaced languages
        let nonSpacedScripts: [ClosedRange<UInt32>] = [
            0x3040...0x309F,  // Hiragana
            0x30A0...0x30FF,  // Katakana
            0x4E00...0x9FFF,  // CJK Unified Ideographs
            0xAC00...0xD7AF,  // Hangul Syllables
            0x0E00...0x0E7F,  // Thai
        ]

        for scalar in text.unicodeScalars {
            for range in nonSpacedScripts {
                if range.contains(scalar.value) {
                    return false
                }
            }
        }

        return true
    }
}

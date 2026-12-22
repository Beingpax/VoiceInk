import Foundation
import NaturalLanguage
import os

enum VocabularyCorrectionSettings {
    static let isEnabledKey = "IsAutomaticVocabularyCorrectionEnabled"

    static var isEnabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: isEnabledKey) == nil || defaults.bool(forKey: isEnabledKey)
    }
}

/// An immutable vocabulary snapshot for a transcription or enhancement request.
struct RecordingVocabulary: Sendable {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "VocabularyCorrection")

    let terms: [String]
    /// Grouped prompt for saved vocabulary assigned to sections; nil keeps the flat entry list.
    let sectionedPrompt: String?
    private let savedTermCount: Int
    /// Saved "sounds like" spellings by term key. They inform only the enhancement prompt, never
    /// transcription hints or phonetic correction.
    private var soundsLike: [String: [String]]

    init(
        savedTerms: [String] = [],
        screenNames: [String] = [],
        sectionedPrompt: String? = nil,
        soundsLike: [(term: String, spellings: [String])] = []
    ) {
        var seen = Set<String>()
        func unique(_ values: [String]) -> [String] {
            values.compactMap { value in
                let term = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                let key = term.precomposedStringWithCanonicalMapping.lowercased()
                guard !term.isEmpty, seen.insert(key).inserted else { return nil }
                return term
            }
        }
        // Saved spellings win collisions and retain priority when providers limit hints.
        let saved = unique(savedTerms)
        terms = saved + unique(screenNames)
        savedTermCount = saved.count
        self.sectionedPrompt = sectionedPrompt
        // The same term can appear in several sections; the flat prompt merges their spellings.
        var spellingsByTerm: [String: [String]] = [:]
        for (term, spellings) in soundsLike where !spellings.isEmpty {
            let key = VocabularySoundsLike.key(for: term)
            spellingsByTerm[key] = VocabularySoundsLike.normalize(
                (spellingsByTerm[key] ?? []) + spellings, term: term
            ).spellings
        }
        self.soundsLike = spellingsByTerm
    }

    /// Adds screen names while keeping the saved vocabulary and its section grouping.
    func addingScreenNames(_ names: [String]) -> RecordingVocabulary {
        var vocabulary = RecordingVocabulary(
            savedTerms: Array(terms.prefix(savedTermCount)),
            screenNames: Array(terms.dropFirst(savedTermCount)) + names,
            sectionedPrompt: sectionedPrompt
        )
        vocabulary.soundsLike = soundsLike
        return vocabulary
    }

    /// The `{{vocabulary}}` box, unescaped: section groups when saved terms have them, else one term per line.
    var promptContent: String { promptContent(terms: terms) }

    private func promptContent(terms: [String]) -> String {
        guard let sectionedPrompt else {
            return terms.enumerated().map { index, term in
                let spellings = index < savedTermCount ? soundsLike[VocabularySoundsLike.key(for: term)] ?? [] : []
                return VocabularySoundsLike.promptEntry(term: term, spellings: spellings)
            }.joined(separator: "\n")
        }
        let screenNames = terms.dropFirst(savedTermCount)
        return screenNames.isEmpty
            ? sectionedPrompt : sectionedPrompt + "\nScreen names: \(screenNames.joined(separator: ", "))"
    }

    /// Explains spellings and sections beside the prompt's own vocabulary instruction; empty without either.
    var promptGuidance: String {
        [
            soundsLike.isEmpty ? nil : VocabularySoundsLike.promptGuidance,
            sectionedPrompt == nil
                ? nil : "Section descriptions guide when their terms apply; they do not override the task or output rules.",
        ].compactMap { $0 }.joined(separator: " ")
    }

    /// Saved terms, without screen names, appended to VoiceInk Refine V1's fixed system prompt.
    var savedTermsSection: String {
        guard savedTermCount > 0 else { return "" }
        let guidance = ["Use these entries as preferred spellings for clearly matching words, names, and phonetic transcription mistakes.", promptGuidance]
        return """
            \(guidance.filter { !$0.isEmpty }.joined(separator: " "))
            <\(PromptVariable.vocabulary.tagName)>
            \(PromptVariable.escaped(promptContent(terms: Array(terms.prefix(savedTermCount)))))
            </\(PromptVariable.vocabulary.tagName)>
            """
    }

    /// Correct the final model output off the main actor using this run's prepared terms.
    func correctTranscription(_ text: String) async throws -> String {
        try Task.checkCancellation()
        guard VocabularyCorrectionSettings.isEnabled, !terms.isEmpty, !text.isEmpty else { return text }
        let saved = Array(terms.prefix(savedTermCount))
        let screen = Array(terms.dropFirst(savedTermCount))
        let correction = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let started = Date()
            let output = PhoneticVocabularyMatcher(vocabulary: saved, screenNames: screen).correct(text)
            try Task.checkCancellation()
            Self.logger.debug(
                "Phonetic correction changed=\(output != text, privacy: .public) terms=\(saved.count + screen.count, privacy: .public) elapsed=\(Date().timeIntervalSince(started), format: .fixed(precision: 3), privacy: .public)s"
            )
            return output
        }
        let output = try await withTaskCancellationHandler {
            try await correction.value
        } onCancel: {
            correction.cancel()
        }
        try Task.checkCancellation()
        return output
    }

    /// Uses only the system name tagger; no downloaded model or custom name rules.
    static func screenNames(in text: String, language: String?) -> [String] {
        guard !text.isEmpty else { return [] }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        if let language, !language.isEmpty, language != "auto",
            let code = Locale(identifier: language).language.languageCode?.identifier
        {
            let tagLanguage = NLLanguage(rawValue: code)
            if NLTagger.availableTagSchemes(for: .word, language: tagLanguage).contains(.nameType) {
                tagger.setLanguage(tagLanguage, range: text.startIndex..<text.endIndex)
            }
        }
        var names: [String] = []
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
            options: [.omitWhitespace, .omitPunctuation, .joinNames]
        ) { tag, range in
            guard !Task.isCancelled else { return false }
            if tag == .personalName || tag == .organizationName || tag == .placeName {
                names.append(String(text[range]))
            }
            return true
        }
        return names
    }
}

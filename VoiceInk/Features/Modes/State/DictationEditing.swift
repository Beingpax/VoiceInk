import Foundation

struct DictationEditing: Codable, Equatable {
    var smart = false
    var code = false
    var correctionCue = ""
    var cursorContext = false

    var cue: String {
        correctionCue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func token(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    private var cueTokens: [String] {
        String(cue.prefix(80)).split(whereSeparator: \.isWhitespace).map { Self.token(String($0)) }.filter { !$0.isEmpty }
    }

    private static func protectedWords(_ vocabulary: [String]) -> Set<String> {
        Set(vocabulary.flatMap { $0.split(whereSeparator: \.isWhitespace).map { Self.token(String($0)) }.filter { !$0.isEmpty } })
    }

    func protectedFillerRanges(in text: String, vocabulary: [String]) -> IndexSet {
        let signal = smart ? cueTokens : []
        let protected = Self.protectedWords(vocabulary)
        guard !protected.isEmpty || !signal.isEmpty else { return [] }
        let words = text.split(whereSeparator: \.isWhitespace)
        let keys = words.map { Self.token(String($0)) }
        var ranges = IndexSet()
        for i in words.indices {
            let end = i + signal.count
            let matches = !signal.isEmpty && signal.count <= 8 && end <= words.count && keys[i..<end].elementsEqual(signal)
            guard matches || protected.contains(keys[i]) else { continue }
            let span = words[i].startIndex..<words[matches ? end - 1 : i].endIndex
            let range = NSRange(span, in: text)
            ranges.insert(integersIn: range.location..<NSMaxRange(range))
        }
        return ranges
    }

    func apply(_ input: String, vocabulary: [String]) -> String {
        guard smart || code else { return input }
        let protected = Self.protectedWords(vocabulary)
        let lines = input.components(separatedBy: .newlines).map { line in
            var words = line.components(separatedBy: " ")
            if smart {
                words = normalizeSpeech(words, protected: protected)
            }
            if code {
                var i = 0
                while i < words.count {
                    if protected.contains(words[i].lowercased()) { i += 1; continue }
                    let limit = min(6, words.count - i)
                    for length in stride(from: limit, through: 2, by: -1) {
                        let span = words[i..<(i + length)]
                        let phrase = span.joined(separator: " ")
                        let suffix = String(phrase.reversed().prefix { ".,;:!?".contains($0) }.reversed())
                        let key = String(phrase.dropLast(suffix.count))
                        guard !span.contains(where: { protected.contains(Self.token($0)) }),
                            let replacement = Self.identifier(key) else { continue }
                        words.replaceSubrange(i..<(i + length), with: [replacement + suffix])
                        break
                    }
                    i += 1
                }
            }
            return words.joined(separator: " ")
        }
        let output = lines.joined(separator: "\n")
        return output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? input : output
    }

    private func removeFillers(_ words: [String], protected: Set<String>, signal: [String]) -> [String] {
        var output = [String]()
        var i = 0
        while i < words.count {
            // Preserve a literal or vocabulary-protected cue even when it contains filler words.
            if !signal.isEmpty, signal.count <= 8, i + signal.count <= words.count,
                words[i..<(i + signal.count)].map(Self.token) == signal {
                output.append(contentsOf: words[i..<(i + signal.count)])
                i += signal.count
                continue
            }
            let word = words[i]
            i += 1
            if !protected.contains(Self.token(word)) {
                let filler = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ","))
                if ["umm", "uhh", "ehh", "mmm", "emmm"].contains(filler) { continue }
                if ["el", "la", "los", "las", "the", "de", "para", "to", "and", "con"].contains(filler),
                    output.last?.lowercased() == filler, word.lowercased() == filler { continue }
            }
            output.append(word)
        }
        return output
    }

    private func normalizeSpeech(_ input: [String], protected: Set<String>) -> [String] {
        let signal = cueTokens
        let words = removeFillers(input, protected: protected, signal: signal)
        let numbers = ["cero", "una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho",
                       "nueve", "diez", "once", "doce"]
        let spanish = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
        let english = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        var output = [String]()
        var i = 0
        while i < words.count {
            let key = Self.token(words[i])
            let days = spanish.contains(key) ? spanish : english
            if !signal.isEmpty, signal.count <= 8, i + signal.count + 1 < words.count,
                days.contains(key) || Int(key) != nil,
                !words[i...i + signal.count + 1].contains(where: { protected.contains(Self.token($0)) }),
                words[i + 1...i + signal.count].map(Self.token) == signal {
                let next = words[i + signal.count + 1].lowercased().trimmingCharacters(in: .punctuationCharacters)
                if (days.contains(key) && days.contains(next)) || (Int(key) != nil && Int(next) != nil) {
                    i += signal.count + 1
                    continue
                }
            }
            if i >= 2, words[i - 2].lowercased() == "a", ["la", "las"].contains(words[i - 1].lowercased()),
                let hour = numbers.firstIndex(of: words[i].lowercased()), hour > 0, i + 2 < words.count,
                words[i + 1] == "y", !words[i...i + 2].contains(where: { protected.contains(Self.token($0)) }),
                let minutes = ["media": "30", "cuarto": "15"][words[i + 2].lowercased()] {
                output.append("\(hour):\(minutes)")
                i += 3
                continue
            }
            output.append(words[i])
            i += 1
        }
        return output
    }

    private static let phrases = [
        "use state": "useState", "use effect": "useEffect", "use ref": "useRef",
        "punto env": ".env", "dot env": ".env", "arroba observable": "@Observable",
        "guion guion dry run": "--dry-run", "guión guión dry run": "--dry-run",
        "dash dash dry run": "--dry-run"
    ]

    private static func identifier(_ phrase: String) -> String? {
        if let literal = phrases[phrase.lowercased()] { return literal }
        let words = phrase.split(separator: " ").map(String.init)
        guard let first = words.first, let last = words.last,
            first.wholeMatch(of: /[a-zA-Z_][a-zA-Z_0-9]*/) != nil,
            last.wholeMatch(of: /[a-zA-Z_][a-zA-Z_0-9]*/) != nil else { return nil }
        let join = words.dropFirst().dropLast().joined(separator: " ").lowercased()
        if ["guion bajo", "guión bajo", "underscore"].contains(join) { return first + "_" + last }
        if words.count == 5, ["barra", "slash"].contains(words[1].lowercased()),
            ["punto", "dot"].contains(words[3].lowercased()),
            words[2].wholeMatch(of: /[a-zA-Z_][a-zA-Z_0-9]*/) != nil,
            ["swift","ts","tsx","js","json","py","rs","md","css","html"].contains(last.lowercased()) {
            return first + "/" + words[2] + "." + last.lowercased()
        }
        return nil
    }
}

extension DictationEditing {
    var cueInstruction: String {
        guard !cue.isEmpty, let data = try? JSONEncoder().encode(String(cue.prefix(80))) else { return "" }
        return """
        When \(String(decoding: data, as: UTF8.self)) clearly signals a spoken self-correction, \
        keep the corrected version and omit the cue. Preserve literal uses of the phrase.
        """
    }
}

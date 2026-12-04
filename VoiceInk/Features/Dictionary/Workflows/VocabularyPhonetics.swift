import Foundation

enum VocabularyPhonetics {
    static func key(_ word: String) -> String {
        strip(code(word))
    }

    /// Consonant code with "_" marking vowel gaps, so repeats across a vowel stay distinct.
    static func code(_ word: String) -> String {
        let letters = Array(word.lowercased().utf8)
        guard !letters.isEmpty, letters.allSatisfy({ (97...122).contains($0) }) else { return "" }
        let a = letters.map { Character(Unicode.Scalar($0)) }
        func at(_ i: Int) -> Character { a.indices.contains(i) ? a[i] : " " }
        func vowel(_ c: Character) -> Bool { "aeiouy".contains(c) }
        func begins(_ value: String, at index: Int) -> Bool {
            let b = Array(value)
            return index + b.count <= a.count && Array(a[index..<(index + b.count)]) == b
        }
        var i = 0
        var code = ""
        if ["kn", "gn", "pn", "wr", "ae"].contains(String(a.prefix(2))) { i = 1 }
        while i < a.count {
            let c = a[i]
            let previous = at(i - 1)
            let next = at(i + 1)
            if c == previous && c != "c" { i += 1; continue }
            switch c {
            case "a", "e", "i", "o", "u":
                code += i == 0 ? "A" : "_"
            case "b": code += "P"
            case "c":
                if next == "h" {
                    code += begins("chae", at: i) ? "K" : "X"
                    i += 1
                } else if begins("cia", at: i) || begins("cio", at: i) {
                    code += "X"; i += 2
                } else if "eiy".contains(next) {
                    code += "S"
                } else {
                    code += "K"
                    if next == "k" || next == "q" || next == "c" { i += 1 }
                }
            case "d":
                if next == "g" && "eiy".contains(at(i + 2)) {
                    code += "J"; i += 2
                } else { code += "T" }
            case "f": code += "F"
            case "g":
                if next == "n" && i + 2 == a.count {
                    break
                } else if next == "h" {
                    if i > 0 && vowel(previous) && i + 2 < a.count && at(i + 2) == "t" { code += "F" }
                    else if i == 0 { code += at(i + 2) == "i" ? "J" : "K" }
                    i += 1
                } else { code += "eiy".contains(next) ? "J" : "K" }
            case "h":
                if (i == 0 || vowel(previous)) && vowel(next) { code += "H" }
            case "j": code += "J"
            case "k": if previous != "c" { code += "K" }
            case "l": code += "L"
            case "m": code += "M"
            case "n": code += "N"
            case "p":
                if next == "h" { code += "F"; i += 1 } else { code += "P" }
            case "q": code += "K"
            case "r": code += "R"
            case "s":
                if next == "h" { code += "X"; i += 1 }
                else if begins("sio", at: i) || begins("sia", at: i) { code += "X"; i += 2 }
                else if next == "c" {
                    code += "eiy".contains(at(i + 2)) ? "S" : "SK"; i += 1
                } else { code += "S" }
            case "t":
                if next == "h" { code += "0"; i += 1 }
                else if begins("tio", at: i) || begins("tia", at: i) { code += "X"; i += 2 }
                else if !begins("tch", at: i) { code += "T" }
            case "v": code += "F"
            case "w", "y": if vowel(next) { code += String(c).uppercased() }
            case "x": code += i == 0 ? "S" : "KS"
            case "z": code += "S"
            default: break
            }
            i += 1
        }
        return collapse(code)
    }

    /// Joins word codes from `code(_:)` into a phrase key comparable with `key(_:)`.
    static func phraseKeyFromCodes(_ codes: [String]) -> String {
        strip(collapse(codes.joined()))
    }

    private static func collapse(_ value: String) -> String {
        var result = ""
        for c in value where c != result.last { result.append(c) }
        return result
    }

    private static func strip(_ value: String) -> String {
        value.replacingOccurrences(of: "_", with: "")
    }

    /// Weighted sound-code alignment. Related sibilants and glides cost less.
    /// This is a heuristic distance, not an acoustic probability or a metric-tree distance.
    static func distance(_ lhs: String, _ rhs: String) -> Double {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        guard !a.isEmpty, !b.isEmpty else { return lhs == rhs ? 0 : 1 }
        // Glides (H, W, Y) are often heard as or written for vowels, so they cost half.
        func weight(_ c: UInt8) -> Double { c == 72 || c == 87 || c == 89 ? 0.5 : 1 }
        var previous = [0.0]
        for y in b { previous.append(previous[previous.count - 1] + weight(y)) }
        for i in a.indices {
            var row = [Double](repeating: 0, count: b.count + 1)
            row[0] = previous[0] + weight(a[i])
            for j in b.indices {
                let x = a[i], y = b[j]
                let substitution: Double
                if x == y { substitution = 0 }
                else if (x == 83 && y == 88) || (x == 88 && y == 83) { substitution = 0.25 }
                else if (x == 74 && y == 88) || (x == 88 && y == 74)
                    || (x == 84 && y == 48) || (x == 48 && y == 84) { substitution = 0.5 }
                else { substitution = max(weight(x), weight(y)) }
                row[j + 1] = min(previous[j + 1] + weight(x), row[j] + weight(y), previous[j] + substitution)
            }
            previous = row
        }
        return previous[b.count] / Double(max(a.count, b.count))
    }
}

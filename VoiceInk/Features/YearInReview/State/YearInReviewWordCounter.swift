import Foundation
import NaturalLanguage

/// Counts Latin words from UTF-8 bytes, for speed, and Japanese words with the system tokenizer.
final class YearInReviewWordCounter {
    private static let lengths = 4...14
    private static let slotCount = 1 << 17

    private struct Slot {
        var hash: UInt64 = 0
        var count = 0
    }

    private let slots = UnsafeMutablePointer<Slot>.allocate(capacity: slotCount)
    private var names: [UInt64: String] = [:]
    private var japanese: [String: Int] = [:]
    private let tokenizer = NLTokenizer(unit: .word)

    init() { slots.initialize(repeating: Slot(), count: Self.slotCount) }

    deinit { slots.deallocate() }

    func add(_ text: String) {
        if text.utf8.contains(0xE3), text.unicodeScalars.contains(where: Self.isKana) { addJapanese(text) }
        var text = text
        text.withUTF8 { bytes in
            guard var next = bytes.baseAddress else { return }
            let end = next + bytes.count
            let lengths = Self.lengths
            var wordStart = next, hash: UInt64 = 14_695_981_039_346_656_037, length = 0, isPlain = true

            while next <= end {
                let byte = next < end ? next.pointee : 32
                if (byte | 32) &- 97 < 26 {
                    if length == 0 { wordStart = next }
                    hash = (hash ^ UInt64(byte | 32)) &* 1_099_511_628_211
                    length += 1
                } else if byte >= 0xC3 && byte <= 0xC9 || byte >= 0x80 && byte < 0xC0 && length > 0 {
                    // Accented letter
                    if length == 0 { wordStart = next }
                    hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
                    if byte >= 0xC0 { length += 1 }
                } else if byte == 39 || byte >= 48 && byte < 58 {
                    // Skip contractions and codes like "v2".
                    isPlain = false
                } else if byte == 0xE2, end - next > 2, next[1] == 0x80, next[2] == 0x98 || next[2] == 0x99 {
                    isPlain = false
                    next += 2
                } else {
                    if isPlain, lengths.contains(length) { count(hash, from: wordStart, to: next) }
                    (hash, length, isPlain) = (14_695_981_039_346_656_037, 0, true)
                    if byte >= 0xC0 { while next + 1 < end, next[1] & 0xC0 == 0x80 { next += 1 } }
                }
                next += 1
            }
        }
    }

    private static func isKana(_ scalar: Unicode.Scalar) -> Bool { (0x3041...0x30FF).contains(scalar.value) }

    private func addJapanese(_ text: String) {
        tokenizer.string = text
        tokenizer.setLanguage(.japanese)
        var word = ""
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let next = String(text[range])
            // An honorific means the word before it is a name.
            if !word.isEmpty, !["さん", "様", "さま", "君", "くん", "ちゃん", "氏"].contains(next) { japanese[word, default: 0] += 1 }
            word = next.count > 1 && isJapanese(next) ? next : ""
            return true
        }
        if !word.isEmpty { japanese[word, default: 0] += 1 }
    }

    /// Hiragana alone is mostly grammar, so a word needs kanji or katakana.
    func isJapanese(_ word: String) -> Bool {
        word.unicodeScalars.allSatisfy { (0x3041...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) || $0.value == 0x3005 }
            && word.unicodeScalars.contains { $0.value >= 0x30A1 }
    }

    private func count(_ hash: UInt64, from start: UnsafePointer<UInt8>, to end: UnsafePointer<UInt8>) {
        var index = Int(truncatingIfNeeded: hash) & (Self.slotCount - 1)
        while slots[index].count > 0 {
            if slots[index].hash == hash {
                slots[index].count += 1
                return
            }
            index = (index + 1) & (Self.slotCount - 1)
        }
        guard names.count < Self.slotCount / 2 else { return }
        slots[index] = Slot(hash: hash, count: 1)
        names[hash] = String(decoding: UnsafeBufferPointer(start: start, count: end - start), as: UTF8.self).lowercased()
    }

    func words(usedAtLeast minimum: Int) -> [YearInReviewData.Item] {
        var counts = japanese
        // "École" and "école" have separate slots but share a name.
        for index in 0..<Self.slotCount where slots[index].count > 0 {
            if let name = names[slots[index].hash] { counts[name, default: 0] += slots[index].count }
        }
        return counts.filter { $0.value >= minimum }
            .map { YearInReviewData.Item(name: $0.key, count: $0.value) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }
}

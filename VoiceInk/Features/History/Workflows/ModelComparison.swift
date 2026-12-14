import Foundation

struct ModelTrial: Identifiable {
    let id = UUID()
    let name: String
    let text: String
    let seconds: Double
    let footprint: UInt64?
    let errorRate: Double?
    let failure: String?
    var differences: String?

    static func changes(from baseline: String, to result: String) -> String? {
        let old = baseline.split(whereSeparator: \.isWhitespace)
        let new = result.split(whereSeparator: \.isWhitespace)
        guard old.count + new.count <= 1200 else { return nil }
        let changes = new.difference(from: old)
        if changes.isEmpty { return String(localized: "Same words as the first result") }
        return changes.removals.reversed().map { change -> String in
            if case .remove(_, let word, _) = change { return "−" + word }
            return ""
        }.joined(separator: " ") + " " + changes.insertions.map { change -> String in
            if case .insert(_, let word, _) = change { return "+" + word }
            return ""
        }.joined(separator: " ")
    }

    static func footprintMiB() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint / 1_048_576 : nil
    }

    static func wordErrorRate(reference: String, result: String) -> Double? {
        func tokens(_ text: String) -> [Substring] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        let expected = tokens(reference)
        let actual = tokens(result)
        guard !expected.isEmpty, actual.count <= 4_000_000 / expected.count else { return nil }
        var previous = Array(0...actual.count)
        for (i, word) in expected.enumerated() {
            if Task.isCancelled { return nil }
            var next = [i + 1]
            for (j, token) in actual.enumerated() {
                next.append(min(previous[j + 1] + 1, next[j] + 1, previous[j] + (word == token ? 0 : 1)))
            }
            previous = next
        }
        return Double(previous[actual.count]) / Double(expected.count)
    }
}

import Foundation

struct TranscriptionOutputFilter {
    static func filter(_ text: String, editing: DictationEditing? = nil, vocabulary: [String] = []) -> String {
        TranscriptionTextFilter.filter(text, fillerWords: FillerWordManager.shared.fillerWords) { cleaned in
            guard let editing, editing.smart || editing.code else { return [] }
            return editing.protectedFillerRanges(in: cleaned, vocabulary: vocabulary)
        }
    }
}

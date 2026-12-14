import Foundation

struct TranscriptionOutputFilter {
    static func filter(_ text: String, editing: DictationEditing? = nil, vocabulary: [String] = [], enhancing: Bool = false) -> String {
        TranscriptionTextFilter.filter(text, fillerWords: FillerWordManager.shared.fillerWords) { cleaned in
            guard let editing, editing.smart || editing.code || (enhancing && !editing.cue.isEmpty) else { return [] }
            return editing.protectedFillerRanges(in: cleaned, vocabulary: vocabulary, enhancing: enhancing)
        }
    }
}

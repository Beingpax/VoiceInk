import Foundation

struct TranscriptionOutputFilter {
    static func filter(
        _ text: String, language: String? = nil, editing: DictationEditing? = nil,
        vocabulary: [String] = [], enhancing: Bool = false
    ) -> String {
        TranscriptionTextFilter.filter(
            text, fillerWords: FillerWordManager.shared.fillerWords, language: language
        ) { cleaned in
            guard let editing, editing.smart || editing.code || (enhancing && !editing.cue.isEmpty) else { return [] }
            return editing.protectedFillerRanges(in: cleaned, vocabulary: vocabulary, enhancing: enhancing)
        }
    }
}

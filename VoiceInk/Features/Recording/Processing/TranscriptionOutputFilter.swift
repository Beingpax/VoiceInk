import Foundation

struct TranscriptionOutputFilter {
    static func filter(_ text: String, language: String? = nil) -> String {
        TranscriptionTextFilter.filter(text, fillerWords: FillerWordManager.shared.fillerWords, language: language)
    }
}

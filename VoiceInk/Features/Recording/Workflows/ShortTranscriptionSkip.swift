import Foundation

/// "Skip short transcriptions" delivers a transcript of a few words without enhancement: a "yes" or a
/// "thank you" gains nothing from a round trip to the model.
enum ShortTranscriptionSkip {
    /// The setting is on and the transcript has no more words than the threshold.
    static func isShort(_ text: String, isEnabled: Bool, wordThreshold: Int) -> Bool {
        isEnabled && WordCounter.count(in: text) <= wordThreshold
    }

    /// The selected text a short transcript is an instruction for, or nil when the transcript is skipped.
    ///
    /// A few words spoken over selected text, in a mode whose prompt uses that text, are an instruction
    /// for it and not a short dictation. The selection is read only when the prompt uses it and
    /// something was said.
    static func selectionToRewrite(
        with transcript: String,
        promptUsesSelectedText: Bool,
        readSelection: () async -> String?
    ) async -> String? {
        guard promptUsesSelectedText,
            !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let selection = await readSelection(),
            !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return selection
    }
}

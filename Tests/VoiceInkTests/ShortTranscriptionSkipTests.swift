import Foundation
import Testing
@testable import VoiceInk

struct ShortTranscriptionSkipTests {
    @Test func aTranscriptWithinTheThresholdIsShort() {
        #expect(ShortTranscriptionSkip.isShort("Yes", isEnabled: true, wordThreshold: 3))
        #expect(ShortTranscriptionSkip.isShort("Make it shorter.", isEnabled: true, wordThreshold: 3))
    }

    @Test func aTranscriptAboveTheThresholdIsNotShort() {
        #expect(!ShortTranscriptionSkip.isShort("Make it a little shorter.", isEnabled: true, wordThreshold: 3))
    }

    @Test func nothingIsShortWhenTheSettingIsOff() {
        #expect(!ShortTranscriptionSkip.isShort("Yes", isEnabled: false, wordThreshold: 3))
    }

    /// Runs `selectionToRewrite` with `selection` as what is selected and counts how often it was read.
    private static func rewrite(
        _ transcript: String, promptUsesSelectedText: Bool, selection: String?
    ) async -> (selection: String?, reads: Int) {
        var reads = 0
        let result = await ShortTranscriptionSkip.selectionToRewrite(
            with: transcript, promptUsesSelectedText: promptUsesSelectedText
        ) {
            reads += 1
            return selection
        }
        return (result, reads)
    }

    // The words are an instruction for the selection, not a short dictation.
    @Test func aShortTranscriptSpokenOverSelectedTextIsEnhancedWithThatText() async {
        let outcome = await Self.rewrite(
            "Make it shorter.", promptUsesSelectedText: true, selection: "The meeting is moved to Friday.")

        #expect(outcome.selection == "The meeting is moved to Friday.")
        #expect(outcome.reads == 1)
    }

    @Test(arguments: [nil, "", "  \n"] as [String?])
    func aShortTranscriptIsSkippedWhenNothingIsSelected(selection: String?) async {
        let outcome = await Self.rewrite("Make it shorter.", promptUsesSelectedText: true, selection: selection)

        #expect(outcome.selection == nil)
        #expect(outcome.reads == 1)
    }

    @Test func theSelectionIsNotReadWhenThePromptDoesNotUseIt() async {
        let outcome = await Self.rewrite(
            "Make it shorter.", promptUsesSelectedText: false, selection: "The meeting is moved to Friday.")

        #expect(outcome.selection == nil)
        #expect(outcome.reads == 0)
    }

    // An empty transcript, such as a trigger word alone, is not an instruction.
    @Test(arguments: ["", "  \n"])
    func theSelectionIsNotReadWhenNothingWasSaid(transcript: String) async {
        let outcome = await Self.rewrite(
            transcript, promptUsesSelectedText: true, selection: "The meeting is moved to Friday.")

        #expect(outcome.selection == nil)
        #expect(outcome.reads == 0)
    }
}

private let voiceInkProcess: pid_t = 7
private let editorProcess: pid_t = 42

/// `SelectedTextCapture.readSelectedText()`: the read that decides about a short transcript.
@MainActor
struct SelectedTextReadTests {
    private final class Pasteboard: SelectionPasteboard {
        private(set) var wasUsed = false

        var changeCount: Int {
            wasUsed = true
            return 0
        }

        func capture() -> ClipboardSnapshot? {
            wasUsed = true
            return nil
        }

        func readText() -> String? {
            wasUsed = true
            return nil
        }

        func markTransient(ifUnchangedSince changeCount: Int) -> ClipboardWriteResult {
            wasUsed = true
            return .changed
        }

        func restore(_ snapshot: ClipboardSnapshot, ifUnchangedSince changeCount: Int) -> ClipboardWriteResult {
            wasUsed = true
            return .changed
        }
    }

    private final class Calls {
        var reads = 0
        var copies = 0
        var menuLookups = 0
    }

    /// `frontmostAfterRead` is the app in front once the selection has been read.
    private static func read(
        _ reading: SelectedTextReading, hasPermission: Bool = true, frontmost: pid_t? = editorProcess,
        frontmostAfterRead: pid_t? = nil
    ) async -> (text: String?, reads: Int, usedCopyOrPasteboard: Bool) {
        let calls = Calls()
        let pasteboard = Pasteboard()
        let environment = SelectedTextCaptureEnvironment(
            hasAccessibilityPermission: { hasPermission },
            frontmostProcessID: { calls.reads > 0 ? (frontmostAfterRead ?? frontmost) : frontmost },
            currentProcessID: voiceInkProcess,
            readSelection: { _ in
                calls.reads += 1
                return reading
            },
            postCopy: { _ in
                calls.copies += 1
                return true
            },
            uptime: { 0 },
            waitForClipboardChange: {},
            findMenuCopy: { _ in
                calls.menuLookups += 1
                return nil
            }
        )
        let text = await SelectedTextCapture(environment: environment, pasteboard: pasteboard).readSelectedText()
        return (text, calls.reads, calls.copies > 0 || calls.menuLookups > 0 || pasteboard.wasUsed)
    }

    @Test func returnsTheSelectionAccessibilityReports() async {
        let outcome = await Self.read(.text("  The meeting is moved to Friday.\n"))

        #expect(outcome.text == "The meeting is moved to Friday.")
        #expect(!outcome.usedCopyOrPasteboard)
    }

    // Copy without a selection copies the current line in some editors, and it goes through the clipboard.
    @Test(arguments: [SelectedTextReading.empty, .unavailable])
    func neverFallsBackToCopy(reading: SelectedTextReading) async {
        let outcome = await Self.read(reading)

        #expect(outcome.text == nil)
        #expect(outcome.reads == 1)
        #expect(!outcome.usedCopyOrPasteboard)
    }

    // The text belongs to the app that was in front when the read started.
    @Test func dropsTheSelectionWhenAnotherAppCameToTheFront() async {
        let outcome = await Self.read(.text("selected"), frontmostAfterRead: 99)

        #expect(outcome.text == nil)
        #expect(!outcome.usedCopyOrPasteboard)
    }

    @Test func readsNothingWithoutAccessibilityPermission() async {
        let outcome = await Self.read(.text("selected"), hasPermission: false)

        #expect(outcome.text == nil)
        #expect(outcome.reads == 0)
        #expect(!outcome.usedCopyOrPasteboard)
    }

    @Test func readsNothingFromVoiceInkItself() async {
        let outcome = await Self.read(.text("selected"), frontmost: voiceInkProcess)

        #expect(outcome.text == nil)
        #expect(outcome.reads == 0)
        #expect(!outcome.usedCopyOrPasteboard)
    }
}

import ApplicationServices
import XCTest
@testable import VoiceInk

final class DictationEditingTests: XCTestCase {
    func testModeRoundTripAndLegacyDefaults() throws {
        var mode = ModeConfig(name: "Work", isAIEnhancementEnabled: true)
        let legacy = try JSONEncoder().encode(mode)
        XCTAssertEqual(try JSONDecoder().decode(ModeConfig.self, from: legacy).editing, .init())
        mode.editing = .init(smart: true, code: true, correctionCue: "rectifico", cursorContext: true)
        let saved = try JSONEncoder().encode(mode)
        let restored = try JSONDecoder().decode(ModeConfig.self, from: saved)
        XCTAssertEqual(restored.editing, mode.editing)
        XCTAssertTrue(restored.editing.cueInstruction.contains("rectifico"))
        XCTAssertTrue(DictationEditing().cueInstruction.isEmpty)
    }

    func testSpokenCode() {
        let editing = DictationEditing(code: true)
        let input = "use state, punto env guion guion dry run user guion bajo id src barra main punto swift arroba observable."
        XCTAssertEqual(editing.apply(input, vocabulary: []), "useState, .env --dry-run user_id src/main.swift @Observable.")
        XCTAssertEqual(editing.apply("la barra espaciadora", vocabulary: []), "la barra espaciadora")
        XCTAssertEqual(DictationEditing().apply(input, vocabulary: []), input)
    }

    func testConservativeCleanup() {
        let editing = DictationEditing(smart: true)
        XCTAssertEqual(editing.apply("ehh, el el dato\numm the the value", vocabulary: []), "el dato\nthe value")
        XCTAssertEqual(editing.apply("mmm muy muy bien", vocabulary: ["MMM"]), "mmm muy muy bien")
        XCTAssertEqual(editing.apply("uhh", vocabulary: []), "uhh")
    }

    func testProtectedSpansAndBilingualCorrections() {
        let editing = DictationEditing(smart: true, code: true, correctionCue: "scratch that")
        for (text, term) in [("punto env,", "env"), ("a las tres y media", "media"),
                             ("Tuesday, scratch that, Thursday", "that")] {
            XCTAssertEqual(editing.apply(text, vocabulary: [term]), text)
        }
        XCTAssertEqual(editing.apply("Tuesday, scratch that, Thursday", vocabulary: []), "Thursday")
        XCTAssertEqual(editing.apply("please scratch that itch", vocabulary: []), "please scratch that itch")
    }

    func testLocalTimeAndExplicitCorrection() {
        let editing = DictationEditing(smart: true, correctionCue: "rectifico")
        XCTAssertEqual(editing.apply("el martes, rectifico, jueves a las tres y media", vocabulary: []), "el jueves a las 3:30")
        XCTAssertEqual(editing.apply("hoy rectifico el documento", vocabulary: []), "hoy rectifico el documento")
    }

    func testCursorContextRequiresTheOptedInRecordingMode() {
        var mode = ModeConfig(name: "Work", isAIEnhancementEnabled: true, editing: .init(cursorContext: true))
        let snapshot = RecordingContextSnapshot(cursor: CursorExcerpt(before: "left", after: "right"), cursorModeID: mode.id)

        XCTAssertTrue(snapshot.cursorPrompt(for: mode)?.contains("left") == true)
        XCTAssertNil(snapshot.cursorPrompt(for: nil))
        var other = mode
        other.id = UUID()
        XCTAssertNil(snapshot.cursorPrompt(for: other))
        mode.editing.cursorContext = false
        XCTAssertNil(snapshot.cursorPrompt(for: mode))
    }

    @MainActor
    func testCursorIsOnlyAddedToTheInitialProviderMessage() {
        let mode = ModeConfig(name: "Editor", isAIEnhancementEnabled: true, editing: .init(cursorContext: true))
        let snapshot = RecordingContextSnapshot(cursor: CursorExcerpt(before: "private", after: "draft"), cursorModeID: mode.id)
        let stored = "Use the vocabulary"
        XCTAssertTrue(AIEnhancementService.providerPrompt(stored, snapshot: snapshot, mode: mode).contains("private"))
        XCTAssertEqual(AIEnhancementService.providerPrompt(stored, snapshot: nil, mode: mode), stored)
    }

    func testFieldChangeAndProtectionFailuresStopBeforeReadingText() {
        let field = CursorField(element: AXUIElementCreateSystemWide())
        let other = CursorField(element: AXUIElementCreateApplication(getpid()))
        let reader = AccessibilityTextReader()
        XCTAssertNil(reader.cursorExcerpt(processID: getpid(), original: field, focused: { _ in other },
            permitted: { _ in XCTFail("Reached the new field"); return false }))
        XCTAssertFalse(CursorField.allows("AXProtectedContent", status: .cannotComplete, value: nil))
        XCTAssertFalse(CursorField.allows("AXProtectedContent", status: .success, value: kCFBooleanTrue))
        XCTAssertFalse(CursorField.allows("AXSubrole", status: .success, value: kAXSecureTextFieldSubrole as CFString))
        XCTAssertTrue(CursorField.allows("AXProtectedContent", status: .attributeUnsupported, value: nil))
    }

    func testCursorExcludesSelectionAndBoundsEachSide() throws {
        let (left, right) = try XCTUnwrap(CursorExcerpt.ranges(selection: .init(location: 200, length: 10), length: 1000))
        XCTAssertEqual(left, NSRange(location: 40, length: 160))
        XCTAssertEqual(right, NSRange(location: 210, length: 160))
        XCTAssertNil(CursorExcerpt.ranges(selection: .init(location: 10, length: Int.max), length: 30))
    }
}

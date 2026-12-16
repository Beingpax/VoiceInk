import ApplicationServices
import XCTest
@testable import VoiceInk

final class FocusedFieldContextTests: XCTestCase {
    func testPromptVariableParsesAndFormatsFocusedField() {
        let prompt = "Use {{focused_field}} for spelling only. Clean up {{transcript}}."

        XCTAssertEqual(PromptVariable.variables(in: prompt), [.focusedField, .transcript])
        XCTAssertEqual(
            PromptVariable.referencingTags(in: prompt),
            "Use <FOCUSED_FIELD> for spelling only. Clean up <TRANSCRIPT>."
        )

        let message = PromptVariable.userMessage(
            transcript: "hello world",
            referencing: [.focusedField, .transcript],
            context: [.focusedField: "Draft with <tag> & notes"]
        )

        XCTAssertEqual(
            message,
            "<FOCUSED_FIELD>\nDraft with &lt;tag&gt; &amp; notes\n</FOCUSED_FIELD>\n\n<TRANSCRIPT>\nhello world\n</TRANSCRIPT>"
        )
    }

    func testPromptVariableOmitsUnreferencedFocusedField() {
        let message = PromptVariable.userMessage(
            transcript: "hello world",
            referencing: [.transcript],
            context: [.focusedField: "Should not be included"]
        )

        XCTAssertEqual(message, "<TRANSCRIPT>\nhello world\n</TRANSCRIPT>")
    }

    func testRejectsSecureAndProtectedFields() {
        XCTAssertTrue(
            FocusedFieldService.isProtectedField(
                role: "AXSecureTextField",
                subrole: nil,
                isProtectedContent: nil
            )
        )
        XCTAssertTrue(
            FocusedFieldService.isProtectedField(
                role: kAXTextFieldRole as String,
                subrole: kAXSecureTextFieldSubrole as String,
                isProtectedContent: false
            )
        )
        XCTAssertTrue(
            FocusedFieldService.isProtectedField(
                role: kAXTextFieldRole as String,
                subrole: nil,
                isProtectedContent: true
            )
        )
        XCTAssertFalse(
            FocusedFieldService.isProtectedField(
                role: kAXTextAreaRole as String,
                subrole: nil,
                isProtectedContent: false
            )
        )
    }

    func testNormalizesAndTruncatesFieldText() {
        XCTAssertNil(FocusedFieldService.normalizedFieldText(nil))
        XCTAssertNil(FocusedFieldService.normalizedFieldText("   \n\t  "))
        XCTAssertEqual(FocusedFieldService.normalizedFieldText("  hello  "), "hello")
        XCTAssertEqual(
            FocusedFieldService.normalizedFieldText("abcdef", maxLength: 4),
            "abcd"
        )
    }

    func testSlicesLongFieldAroundCursorSelection() {
        let text = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        let sliced = FocusedFieldService.normalizedFieldText(
            text,
            selection: NSRange(location: 30, length: 0),
            maxLength: 12
        )

        XCTAssertEqual(sliced, "LMNOPQRSTUVW")
    }

    func testSlicesLongFieldWithEmojiSurrogatePairsWithinCap() {
        let text = String(repeating: "😀", count: 40)
        let sliced = FocusedFieldService.normalizedFieldText(
            text,
            selection: NSRange(location: 21, length: 0),
            maxLength: 10
        )

        XCTAssertNotNil(sliced)
        XCTAssertLessThanOrEqual(sliced?.utf16.count ?? Int.max, 10)
        XCTAssertGreaterThan(sliced?.count ?? 0, 0)
    }

    func testAbortsInitialReadWhenFrontmostAppChanges() async {
        final class State: @unchecked Sendable {
            var frontmostPID: pid_t = 100
        }

        let state = State()
        let environment = FocusedFieldCaptureEnvironment(
            hasAccessibilityPermission: { true },
            frontmostProcessID: { state.frontmostPID },
            currentProcessID: 999,
            readFieldText: { _ in
                state.frontmostPID = 200
                return "Stale text from previous app"
            },
            acquireWebAccessibility: { _ in false },
            releaseWebAccessibility: { _ in },
            sleepBeforeRetry: {}
        )

        let result = await FocusedFieldService.fetchFocusedFieldText(
            retryOnMiss: false,
            environment: environment
        )

        XCTAssertNil(result)
    }

    func testAbortsRetryWhenFrontmostAppChanges() async {
        final class State: @unchecked Sendable {
            var frontmostPID: pid_t = 100
            var readPIDs: [pid_t] = []
        }

        let state = State()
        let environment = FocusedFieldCaptureEnvironment(
            hasAccessibilityPermission: { true },
            frontmostProcessID: { state.frontmostPID },
            currentProcessID: 999,
            readFieldText: { pid in
                state.readPIDs.append(pid)
                return pid == 200 ? "Secret text from another app" : nil
            },
            acquireWebAccessibility: { _ in true },
            releaseWebAccessibility: { _ in },
            sleepBeforeRetry: {
                state.frontmostPID = 200
            }
        )

        let result = await FocusedFieldService.fetchFocusedFieldText(
            retryOnMiss: true,
            environment: environment
        )

        XCTAssertNil(result)
        XCTAssertEqual(state.readPIDs, [100])
    }

    func testRetriesSameProcessUntilFieldBecomesReadable() async {
        final class State: @unchecked Sendable {
            var attempts = 0
        }

        let state = State()
        let environment = FocusedFieldCaptureEnvironment(
            hasAccessibilityPermission: { true },
            frontmostProcessID: { 100 },
            currentProcessID: 999,
            readFieldText: { pid in
                XCTAssertEqual(pid, 100)
                state.attempts += 1
                return state.attempts >= 2 ? "  Ready text  " : nil
            },
            acquireWebAccessibility: { _ in true },
            releaseWebAccessibility: { _ in },
            sleepBeforeRetry: {}
        )

        let result = await FocusedFieldService.fetchFocusedFieldText(
            retryOnMiss: true,
            environment: environment
        )

        XCTAssertEqual(result, "Ready text")
        XCTAssertEqual(state.attempts, 2)
    }

    func testSkipsSelfProcessAndMissingAccessibilityPermission() async {
        let selfEnv = FocusedFieldCaptureEnvironment(
            hasAccessibilityPermission: { true },
            frontmostProcessID: { 999 },
            currentProcessID: 999,
            readFieldText: { _ in "Should never read" },
            acquireWebAccessibility: { _ in false },
            releaseWebAccessibility: { _ in },
            sleepBeforeRetry: {}
        )
        let selfResult = await FocusedFieldService.fetchFocusedFieldText(environment: selfEnv)
        XCTAssertNil(selfResult)

        let untrustedEnv = FocusedFieldCaptureEnvironment(
            hasAccessibilityPermission: { false },
            frontmostProcessID: { 100 },
            currentProcessID: 999,
            readFieldText: { _ in "Should never read" },
            acquireWebAccessibility: { _ in false },
            releaseWebAccessibility: { _ in },
            sleepBeforeRetry: {}
        )
        let untrustedResult = await FocusedFieldService.fetchFocusedFieldText(environment: untrustedEnv)
        XCTAssertNil(untrustedResult)
    }
}

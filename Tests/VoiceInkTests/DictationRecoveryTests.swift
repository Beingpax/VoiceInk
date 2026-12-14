import XCTest
@testable import VoiceInk

final class DictationRecoveryTests: XCTestCase {
    let target = PasteApplication(processID: 2, bundleIdentifier: "test")

    func testEmptyEnhancementPreservesOriginalAndStreamingOnlyRetryIsHidden() throws {
        let empty = try XCTUnwrap(RecoveryOffer(failed: false, enhancementFailed: false, paste: .commandNotPosted,
            original: "usable", result: "  ", destination: .originalApplication(target)))
        let failure = try XCTUnwrap(RecoveryOffer(failed: true, enhancementFailed: false, paste: nil,
            original: "", result: nil, destination: .originalApplication(target)))

        XCTAssertEqual(empty.reason, .enhancement)
        XCTAssertEqual(empty.text, "usable")
        XCTAssertEqual(empty.original, "usable")
        XCTAssertFalse(failure.canRetryRecognition(.cartesia))
        XCTAssertTrue(failure.canRetryRecognition(.whisper))
    }

    func testFailedRecognitionDoesNotOfferErrorText() throws {
        let offer = try XCTUnwrap(RecoveryOffer(failed: true, enhancementFailed: false, paste: nil,
                                              original: "error", result: nil, destination: .originalApplication(target)))
        XCTAssertNil(offer.original)
        XCTAssertNil(offer.text)
        XCTAssertTrue(offer.canPaste(frontmost: target))
        XCTAssertFalse(offer.canPaste(frontmost: PasteApplication(processID: 3, bundleIdentifier: "test")))
    }

    func testNoDuplicateOrUnpinnedPaste() throws {
        for outcome in [CursorPaster.PasteResult.commandPosted, .commandPartiallyPosted] {
            let offer = try XCTUnwrap(RecoveryOffer(failed: false, enhancementFailed: true, paste: outcome,
                original: "raw", result: "raw", destination: .originalApplication(target)))
            XCTAssertNil(offer.target)
            XCTAssertEqual(offer.text, "raw")
        }
        let unpinned = try XCTUnwrap(RecoveryOffer(failed: false, enhancementFailed: false, paste: .commandNotPosted,
            original: "raw", result: "edited", destination: .currentApplication))
        XCTAssertEqual(unpinned.text, "edited")
        XCTAssertFalse(unpinned.canPaste(frontmost: nil))
    }

    func testSilentOnSuccessOrCancellation() {
        for outcome in [CursorPaster.PasteResult.cancelled, .commandPosted] {
            XCTAssertNil(RecoveryOffer(failed: false, enhancementFailed: false, paste: outcome,
                                      original: "raw", result: "edited", destination: .originalApplication(target)))
        }
    }
}

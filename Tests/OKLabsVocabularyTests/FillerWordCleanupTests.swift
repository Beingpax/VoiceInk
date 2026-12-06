import XCTest

@testable import OKLabsVocabulary

final class FillerWordCleanupTests: XCTestCase {
    private let fillers = ["э-э", "э-э-э", "м-м", "м-м-м"]

    func testRemovesOnlyWholeRussianFillers() {
        let original = "Э-э-э, открой T3. М-м, это, блядь, три файла."
        XCTAssertEqual(
            FillerWordCleanup.remove(from: original, fillers: fillers, language: "ru"),
            "Открой T3. Это, блядь, три файла."
        )
    }

    func testPreservesCompoundsAndQuotedLiteralFillers() {
        let original = "Оставь «э-э-э», «м-м-м», м-м-модель и префикс-м-м."
        XCTAssertEqual(FillerWordCleanup.remove(from: original, fillers: fillers, language: "ru"), original)
    }
}

import XCTest

@testable import OKLabsVocabulary

final class FillerWordCleanupTests: XCTestCase {
    private let fillers = ["э-э", "э-э-э", "м-м", "м-м-м"]

    func testRemovesOnlyWholeRussianFillers() {
        let original = "Э-э-э, открой T3 и проверь. М-м, это, блядь, три файла."
        XCTAssertEqual(
            FillerWordCleanup.remove(from: original, fillers: fillers, language: "ru"),
            "Открой T3 и проверь. Это, блядь, три файла."
        )
    }

    func testPreservesCompoundsAndQuotedLiteralFillers() {
        let original = "Оставь «э-э-э», «м-м-м», м-м-модель и префикс-м-м."
        XCTAssertEqual(FillerWordCleanup.remove(from: original, fillers: fillers, language: "ru"), original)
    }

    func testRussianStretchesAndAbandonedStartsAreCleaned() {
        let input = "Почемуу был зависший экран? Иии системааа обновилась. Какой-тооо сбой. Кроме тогооо. А-а-а, показало обновление. А ввв-- когда открыл, там было три файла. Блядь."
        let expected = "Почему был зависший экран? И система обновилась. Какой-то сбой. Кроме того. Показало обновление. А когда открыл, там было три файла. Блядь."
        let words: Set<String> = ["почему", "система", "какой-то", "того"]
        XCTAssertEqual(
            FillerWordCleanup.remove(
                from: input, fillers: fillers, language: "auto", recognizesRussianWord: { words.contains($0.lowercased()) }),
            expected)
    }

    func testRussianCleanupPreservesValidRepeatsAndProtectedText() {
        let input = "Змеее, гдеее линии? T3, ООО, Ватерлоо, соорганизатор и зооотдел. «Почему почемууу?» `почемууу` https://example.test/почемууу."
        let expected = "Змее, где линии? T3, ООО, Ватерлоо, соорганизатор и зооотдел. «Почему почемууу?» `почемууу` https://example.test/почемууу."
        let words: Set<String> = ["зме", "змее", "где", "линии", "ватерлоо", "почему"]
        XCTAssertEqual(
            FillerWordCleanup.remove(
                from: input, fillers: fillers, language: "ru", recognizesRussianWord: { words.contains($0.lowercased()) }),
            expected)
    }

    func testRussianCleanupPreservesMorningSampleAndUnknownWords() {
        let input = "Э-э, открой T3 и проверь. М-м, блядь, где три файла? Ксурооо."
        let expected = "Открой T3 и проверь. Блядь, где три файла? Ксурооо."
        XCTAssertEqual(
            FillerWordCleanup.remove(from: input, fillers: fillers, language: "auto", recognizesRussianWord: { _ in false }),
            expected)
    }
}

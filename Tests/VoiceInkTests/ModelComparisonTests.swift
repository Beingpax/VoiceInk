import XCTest
@testable import VoiceInk

final class ModelComparisonTests: XCTestCase {
    func testWordErrorRate() {
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "Qué tal", result: "¿QUÉ tal?"), 0)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "a b", result: "a c"), 0.5)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "a b", result: "a"), 0.5)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "a", result: "a b c"), 2)
        XCTAssertEqual(ModelTrial.wordErrorRate(reference: "uno", result: ""), 1)
        XCTAssertNil(ModelTrial.wordErrorRate(reference: "", result: "hola"))
        let long = String(repeating: "word ", count: 2100)
        XCTAssertNil(ModelTrial.wordErrorRate(reference: long, result: long))
    }

    func testChanges() {
        XCTAssertEqual(ModelTrial.changes(from: "el viernes", to: "el jueves"), "−viernes +jueves")
    }

    func testLocalOnly() {
        XCTAssertEqual(Set(ModelProvider.allCases.filter(\.transcribesLocally)), [.nativeApple, .fluidAudio, .whisper, .transcribeCpp])
    }
}

import Foundation
import XCTest
@testable import ScribeCore

final class ScribeBatchRequestTests: XCTestCase {
    func testBatchFallbackCarriesTheLiveNoVerbatimSetting() throws {
        for noVerbatim in [false, true] {
            let request = ScribeBatchRequest.build(
                audio: Data([1, 2, 3]), fileName: "test.wav", apiKey: "test-key",
                model: ScribeModels.batchV3, language: "ru",
                keyterms: ["An ElevenLabs phrase", "invalid[term]"], noVerbatim: noVerbatim,
                timeout: 30, boundary: "test-boundary"
            )
            let body = try XCTUnwrap(request.httpBody)
            let text = try XCTUnwrap(String(data: body, encoding: .utf8))
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url, ScribeBatchRequest.endpoint)
            XCTAssertEqual(request.value(forHTTPHeaderField: "xi-api-key"), "test-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "multipart/form-data; boundary=test-boundary")
            XCTAssertTrue(text.contains("name=\"no_verbatim\"\r\n\r\n\(noVerbatim)\r\n"))
            XCTAssertEqual(text.components(separatedBy: "name=\"no_verbatim\"").count, 2)
            XCTAssertTrue(text.contains("name=\"model_id\"\r\n\r\nscribe_v3\r\n"))
            XCTAssertTrue(text.contains("name=\"language_code\"\r\n\r\nru\r\n"))
            XCTAssertTrue(text.contains("name=\"keyterms\"\r\n\r\nAn ElevenLabs phrase\r\n"))
            XCTAssertFalse(text.contains("invalid[term]"))
            XCTAssertNotNil(body.range(of: Data([1, 2, 3])))
        }
    }

    func testBatchAutoLanguageOmitsLanguageCode() throws {
        let request = ScribeBatchRequest.build(
            audio: Data(), fileName: "test.wav", apiKey: "test-key", model: ScribeModels.batchV2, language: "auto",
            keyterms: [], noVerbatim: false, timeout: 15
        )
        let text = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertFalse(text.contains("language_code"))
        XCTAssertEqual(request.timeoutInterval, 15)
    }
}

import Foundation
import Testing
@testable import VoiceInk

struct TranscriptionFailureMessageTests {
    private static let sent: Int64 = 3_147_872
    private static let expected: Int64 = 9_739_424

    private static func message(_ body: String, sent: Int64?) -> String {
        OpenAICompatibleTranscriptionService.failureMessage(
            body: Data(body.utf8), bytesSent: sent, bytesExpected: expected)
    }

    private static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    // What the server says is shown as it is, even when it answered before the upload finished.
    @Test func theServersTextIsShownAsItIs() {
        let body = #"{"error": {"message": "Incorrect API key provided"}}"#
        #expect(Self.message(body, sent: 700_000) == body)
        #expect(Self.message(body, sent: Self.expected) == body)
    }

    private static func note(percent: Int64) -> String {
        String(
            format: String(
                localized: "The server sent no details and answered before the upload finished (%lld%% of %@ sent)."),
            percent, size(expected))
    }

    @Test func anEmptyAnswerToAnUnfinishedUploadSaysHowMuchWasSent() {
        #expect(Self.message("", sent: Self.sent) == Self.note(percent: 32))
        #expect(Self.message("", sent: 0) == Self.note(percent: 0))
    }

    // One byte short is still short: the share is rounded down.
    @Test func anAlmostFinishedUploadDoesNotReadAsFinished() {
        #expect(Self.message("", sent: Self.expected - 1) == Self.note(percent: 99))
    }

    @Test func aBlankAnswerCountsAsEmpty() {
        #expect(Self.message(" \r\n", sent: Self.sent) == Self.message("", sent: Self.sent))
    }

    // Nothing to add: the error itself then says that the server sent no details.
    @Test func anEmptyAnswerToAFinishedUploadAddsNothing() {
        #expect(Self.message("", sent: Self.expected).isEmpty)
    }

    @Test func unknownProgressAddsNothing() {
        #expect(Self.message("", sent: nil).isEmpty)
    }

    @Test func anAnswerThatIsNotTextKeepsItsPlaceholder() {
        let message = OpenAICompatibleTranscriptionService.failureMessage(
            body: Data([0xFF, 0xFE, 0xFD]), bytesSent: Self.sent, bytesExpected: Self.expected)
        #expect(message == "No error message")
    }

    // The answer is the last exchange's. After a redirect that one may be a GET, which carried no upload.
    @Test func theUploadIsCountedInTheExchangeTheAnswerCameFrom() {
        typealias Service = OpenAICompatibleTranscriptionService
        let post: (method: String?, bodyBytes: Int64) = (method: "POST", bodyBytes: 200_311)
        #expect(Service.uploadedBodyBytes(of: [(method: "POST", bodyBytes: 3_145_728)]) == 3_145_728)
        #expect(Service.uploadedBodyBytes(of: [post, (method: "POST", bodyBytes: 120_000)]) == 120_000)
        #expect(Service.uploadedBodyBytes(of: [post, (method: "GET", bodyBytes: 0)]) == nil)
        #expect(Service.uploadedBodyBytes(of: []) == nil)
    }

    @Test func anErrorWithoutDetailsSaysSo() {
        for message in ["", " \n"] {
            let description = CloudTranscriptionError.apiRequestFailed(statusCode: 500, message: message)
                .errorDescription
            #expect(description?.contains("500") == true)
            #expect(description?.contains(String(localized: "The server sent no details.")) == true)
        }
    }

    @Test func anErrorWithDetailsShowsThem() {
        let description = CloudTranscriptionError.apiRequestFailed(statusCode: 429, message: "Rate limit reached")
            .errorDescription
        #expect(description?.hasSuffix("Rate limit reached") == true)
        #expect(description?.contains(String(localized: "The server sent no details.")) == false)
    }
}

import XCTest
@testable import VoiceInk

/// Only synthetic frames belong here. Never record the user's account or dictations.
private final class ReplayWire: CodexTransport {
    enum Failure: Error { case exhausted, mismatch }
    var running = true
    var frames: [Substring]

    init(_ transcript: String) {
        frames = transcript.split(separator: "\n")
    }

    func close() { running = false }

    private func next(_ direction: Character, _ deadline: CodexDeadline) throws -> CodexMessage {
        try deadline.check()
        guard !frames.isEmpty else { throw Failure.exhausted }
        let line = frames.removeFirst()
        guard line.first == direction,
            let message = try JSONSerialization.jsonObject(with: Data(line.dropFirst().utf8)) as? CodexMessage
        else { throw Failure.mismatch }
        return message
    }

    func send(_ message: CodexMessage, by deadline: CodexDeadline) throws {
        let expected = try next(">", deadline)
        guard NSDictionary(dictionary: expected).isEqual(to: message) else { throw Failure.mismatch }
    }

    func receive(by deadline: CodexDeadline) throws -> CodexMessage {
        try next("<", deadline)
    }
}

final class CodexReplayTests: XCTestCase {
    private let fixture = """
    >{"id":1,"method":"initialize","params":{"clientInfo":{"name":"voiceink","version":"1"},"capabilities":{"experimentalApi":true}}}
    <{"id":1,"result":{"userAgent":"cli/0.177.4 (test)"}}
    >{"method":"initialized","params":{}}
    >{"id":2,"method":"account/read","params":{"refreshToken":false}}
    <{"id":2,"result":{"account":{"type":"chatgpt"}}}
    >{"id":3,"method":"mcpServerStatus/list","params":{}}
    <{"id":3,"result":{"data":[],"nextCursor":null}}
    >{"id":4,"method":"model/list","params":{}}
    <{"id":4,"result":{"data":[{"model":"test","displayName":"VoiceInk test","hidden":false,"inputModalities":["text"],"supportedReasoningEfforts":[{"reasoningEffort":"low"}],"defaultReasoningEffort":"low"}]}}
    >{"id":5,"method":"thread/start","params":{"model":"test","ephemeral":true,"environments":[],"allowProviderModelFallback":false,"approvalPolicy":"never","sandbox":"read-only","baseInstructions":"Transform text according to SYSTEM_MESSAGE. Return only the result. Never use tools."}}
    <{"id":5,"result":{"thread":{"ephemeral":true,"environments":[],"id":"t"},"model":"test","modelProvider":"openai","approvalPolicy":"never","sandbox":{"type":"readOnly","networkAccess":false},"instructionSources":[]}}
    >{"id":6,"method":"turn/start","params":{"threadId":"t","effort":"low","input":[{"type":"text","text":"hola"}]}}
    <{"method":"item/completed","params":{"threadId":"t","turnId":"a","item":{"type":"agentMessage","phase":"final_answer","text":"Hola."}}}
    <{"method":"item/completed","params":{"threadId":"t","turnId":"old","item":{"type":"agentMessage","text":"Late"}}}
    <{"method":"turn/completed","params":{"threadId":"t","turn":{"id":"a","status":"completed"}}}
    <{"id":6,"result":{"turn":{"id":"a"}}}
    >{"id":7,"method":"thread/unsubscribe","params":{"threadId":"t"}}
    <{"id":7,"result":{}}
    """

    private func replay(_ text: String) throws -> String {
        let wire = ReplayWire(text)
        let server = CodexServer(transport: wire)
        let deadline = CodexDeadline(seconds: 2)
        try server.prepare(CodexOptions(model: "test"), by: deadline)
        let answer = try server.complete("hola", by: deadline)
        try server.unsubscribe()
        XCTAssertTrue(wire.frames.isEmpty)
        return answer
    }

    func testPinnedProtocolAndEarlyEvents() throws {
        XCTAssertEqual(try replay(fixture), "Hola.")
    }

    func testRejectsDriftAndToolActivity() {
        for (old, new) in [("0.177.4", "0.177.5"), ("agentMessage", "commandExecution"),
                           ("networkAccess\":false", "networkAccess\":true"), ("completed\"", "interrupted\"")] {
            XCTAssertThrowsError(try replay(fixture.replacingOccurrences(of: old, with: new)))
        }
    }

    func testToolActivityInvalidatesAnOtherwiseValidAnswer() {
        let marker = #"<{"method":"turn/completed""#
        let tool = #"<{"method":"item/started","params":{"threadId":"t","turnId":"a","item":{"type":"commandExecution"}}}"#
        XCTAssertThrowsError(try replay(fixture.replacingOccurrences(of: marker, with: tool + "\n" + marker))) {
            guard case CodexError.isolation = $0 else { return XCTFail("Unexpected error: \($0)") }
        }
    }

    func testInterruptedReadAndFreshConnection() throws {
        XCTAssertThrowsError(try replay(fixture.components(separatedBy: "<{\"id\":6")[0]))
        XCTAssertEqual(try replay(fixture), "Hola.")
    }
}

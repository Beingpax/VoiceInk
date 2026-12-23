import Testing
@testable import VoiceInk

struct TemperatureFallbackTests {
    // The test target does not link LLMkit, so a local error stands in for `LLMKitError.httpError`.
    private struct ServerError: Error, Equatable {
        let statusCode: Int
        let message: String
    }

    // The body OpenAI and Azure OpenAI return for a GPT-5.x model when temperature is not 1.
    private static let rejectedTemperature = """
        { "error": { "message": "Unsupported value: 'temperature' does not support 0.3 with this model. \
        Only the default (1) value is supported.", "type": "invalid_request_error", \
        "param": "temperature", "code": "unsupported_value" } }
        """

    private static func isRejected(_ error: Error) -> Bool {
        guard let error = error as? ServerError else { return false }
        return TemperatureFallback.isRejectedTemperature(statusCode: error.statusCode, message: error.message)
    }

    // MARK: - Recognising the rejection

    @Test func detectsARejectedTemperature() {
        #expect(TemperatureFallback.isRejectedTemperature(statusCode: 400, message: Self.rejectedTemperature))
    }

    @Test func matchesTheParameterNameInAnyCase() {
        #expect(TemperatureFallback.isRejectedTemperature(statusCode: 400, message: "Unsupported parameter: Temperature"))
    }

    // Wordings that say the value is refused, without an OpenAI-style error object.
    @Test(arguments: [
        "Unsupported parameter: 'temperature' is not supported with this model.",
        "litellm.UnsupportedParamsError: O-series models don't support temperature=0.3. Only temperature=1 is supported.",
        "invalid temperature: only 1 is allowed for this model",
    ])
    func detectsARejectionInPlainText(message: String) {
        #expect(TemperatureFallback.isRejectedTemperature(statusCode: 400, message: message))
    }

    @Test func trustsTheParameterAnErrorObjectNames() {
        let namesTemperature = #"{ "error": { "message": "The value must be 1 for this model.", "param": "temperature" } }"#
        #expect(TemperatureFallback.isRejectedTemperature(statusCode: 400, message: namesTemperature))
    }

    // An echo of the request carries the word without saying anything about it.
    @Test(arguments: [
        #"Could not parse the request body: {"model": "m", "temperature": 0.3, "messages": []}"#,
        #"{ "error": { "message": "messages: field required", "param": "messages" }, "request": { "temperature": 0.3 } }"#,
        #"{ "error": { "message": "Tool 'get_temperature' was not found", "param": null } }"#,
    ])
    func ignoresABodyThatOnlyMentionsTemperature(message: String) {
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 400, message: message))
    }

    @Test func ignoresOtherBadRequests() {
        let unknownModel = #"{ "error": { "message": "The model `gpt-x` does not exist", "param": "model" } }"#
        let otherParameter = """
            { "error": { "message": "Unsupported parameter: 'max_tokens' is not supported with this model. \
            Use 'max_completion_tokens' instead.", "param": "max_tokens", "code": "unsupported_parameter" } }
            """
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 400, message: unknownModel))
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 400, message: otherParameter))
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 400, message: ""))
    }

    @Test func ignoresOtherStatusCodes() {
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 401, message: Self.rejectedTemperature))
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 429, message: Self.rejectedTemperature))
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 500, message: Self.rejectedTemperature))
    }

    // MARK: - Repeating the request

    @Test func sendsThePreferredTemperatureOnceWhenTheServerAcceptsIt() async throws {
        var sent: [Double] = []
        let output = try await TemperatureFallback.run { temperature in
            sent.append(temperature)
            return "cleaned"
        } isRejected: {
            Self.isRejected($0)
        }
        #expect(output == "cleaned")
        #expect(sent == [0.3])
    }

    @Test func repeatsOnceWithTheDefaultWhenThePreferredTemperatureIsRejected() async throws {
        var sent: [Double] = []
        let output = try await TemperatureFallback.run { temperature in
            sent.append(temperature)
            guard temperature == 1.0 else {
                throw ServerError(statusCode: 400, message: Self.rejectedTemperature)
            }
            return "cleaned"
        } isRejected: {
            Self.isRejected($0)
        }
        #expect(output == "cleaned")
        #expect(sent == [0.3, 1.0])
    }

    @Test func doesNotRepeatAfterAnotherFailure() async {
        var sent: [Double] = []
        let unauthorized = ServerError(statusCode: 401, message: "Incorrect API key provided")
        await #expect(throws: unauthorized) {
            let _: String = try await TemperatureFallback.run { temperature in
                sent.append(temperature)
                throw unauthorized
            } isRejected: {
                Self.isRejected($0)
            }
        }
        #expect(sent == [0.3])
    }

    @Test func throwsTheSecondFailureInsteadOfRepeatingAgain() async {
        var sent: [Double] = []
        let rejection = ServerError(statusCode: 400, message: Self.rejectedTemperature)
        await #expect(throws: rejection) {
            let _: String = try await TemperatureFallback.run { temperature in
                sent.append(temperature)
                throw rejection
            } isRejected: {
                Self.isRejected($0)
            }
        }
        #expect(sent == [0.3, 1.0])
    }
}

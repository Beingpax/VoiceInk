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

    @Test func ignoresOtherBadRequests() {
        let unknownModel = #"{ "error": { "message": "The model `gpt-x` does not exist", "param": "model" } }"#
        #expect(!TemperatureFallback.isRejectedTemperature(statusCode: 400, message: unknownModel))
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

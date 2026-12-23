import Foundation

/// A custom enhancement model sends its requests to the URL in "Base URL" as it is saved.
/// Other OpenAI-compatible clients take a base URL such as `https://api.example.com/v1`
/// and add `/chat/completions` themselves, so that is what people often enter.
enum ChatCompletionsEndpoint {
    private static let suffix = "/chat/completions"

    /// Not Found and Method Not Allowed: the server has no chat completions route at the URL.
    private static let missingRouteStatusCodes: Set<Int> = [404, 405]

    /// The URL with `/chat/completions` added to its path.
    /// Nil when the path already ends with it or the text is not a URL with a host.
    static func appendingPath(to entered: String) -> String? {
        let entered = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: entered), components.host?.isEmpty == false else {
            return nil
        }

        var path = components.percentEncodedPath
        while path.hasSuffix("/") {
            path.removeLast()
        }
        guard !path.hasSuffix(suffix) else {
            return nil
        }

        components.percentEncodedPath = path + suffix
        return components.string
    }

    /// Tests the URL as entered. Only when the server answers that it has no such route,
    /// tests the same URL as a base URL. Returns the URL that passed, or the entered URL
    /// with its own failure.
    static func firstPassing(
        entered: String,
        test: (String) async -> (result: ConnectionTestResult, statusCode: Int?)
    ) async -> (url: String, result: ConnectionTestResult) {
        let enteredTest = await test(entered)
        guard case .failure = enteredTest.result,
            let statusCode = enteredTest.statusCode, missingRouteStatusCodes.contains(statusCode),
            !Task.isCancelled,
            let asBaseURL = appendingPath(to: entered)
        else {
            return (entered, enteredTest.result)
        }

        if case .success = await test(asBaseURL).result {
            return (asBaseURL, .success)
        }
        return (entered, enteredTest.result)
    }
}

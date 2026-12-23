import Testing
@testable import VoiceInk

struct ChatCompletionsEndpointTests {
    // MARK: - appendingPath

    @Test(arguments: [
        ("https://api.openai.com/v1", "https://api.openai.com/v1/chat/completions"),
        ("https://api.groq.com/openai/v1", "https://api.groq.com/openai/v1/chat/completions"),
        (
            "https://generativelanguage.googleapis.com/v1beta/openai",
            "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        ),
        ("https://api.deepseek.com", "https://api.deepseek.com/chat/completions"),
        ("http://localhost:3000/api", "http://localhost:3000/api/chat/completions"),
        ("http://[::1]:1234/v1", "http://[::1]:1234/v1/chat/completions"),
    ])
    func addsThePathToABaseURL(entered: String, expected: String) {
        #expect(ChatCompletionsEndpoint.appendingPath(to: entered) == expected)
    }

    @Test func ignoresTrailingSlashesAndSurroundingWhitespace() {
        #expect(
            ChatCompletionsEndpoint.appendingPath(to: "  https://example.com/v1//\n")
                == "https://example.com/v1/chat/completions")
        #expect(
            ChatCompletionsEndpoint.appendingPath(to: "https://example.com/")
                == "https://example.com/chat/completions")
    }

    @Test func keepsTheQuery() {
        #expect(
            ChatCompletionsEndpoint.appendingPath(
                to: "https://example.openai.azure.com/openai/deployments/gpt-5?api-version=2025-04-01-preview")
                == "https://example.openai.azure.com/openai/deployments/gpt-5/chat/completions?api-version=2025-04-01-preview"
        )
    }

    @Test(arguments: [
        "https://api.openai.com/v1/chat/completions",
        "https://api.openai.com/v1/chat/completions/",
        "https://example.openai.azure.com/openai/deployments/gpt-5/chat/completions?api-version=2025-04-01-preview",
    ])
    func hasNothingToAddToAFullEndpoint(entered: String) {
        #expect(ChatCompletionsEndpoint.appendingPath(to: entered) == nil)
    }

    @Test(arguments: ["", "not a url", "api.example.com/v1", "/v1"])
    func hasNothingToAddToTextWithoutAHost(entered: String) {
        #expect(ChatCompletionsEndpoint.appendingPath(to: entered) == nil)
    }

    // MARK: - firstPassing

    /// Runs `firstPassing` against a server that accepts only `working` and answers every other URL
    /// with `status` (nil: no HTTP answer). Records the URLs it was asked to test.
    private static func run(
        entered: String,
        working: Set<String>,
        status: Int? = 404
    ) async -> (url: String, failure: String?, tested: [String]) {
        var tested: [String] = []
        let outcome = await ChatCompletionsEndpoint.firstPassing(entered: entered) { url in
            tested.append(url)
            return working.contains(url) ? (.success, 200) : (.failure(message: "failed at \(url)"), status)
        }

        switch outcome.result {
        case .success:
            return (outcome.url, nil, tested)
        case .failure(let message):
            return (outcome.url, message, tested)
        }
    }

    // A server may take chat completions at the bare host or at `/v1` itself.
    @Test(arguments: [
        "https://gateway.example.com",
        "https://gateway.example.com/v1",
        "https://example.cloud.databricks.com/serving-endpoints/my-model/invocations",
        "https://api.openai.com/v1/chat/completions",
    ])
    func aURLThatPassesAsEnteredIsTestedOnceAndKept(entered: String) async {
        let outcome = await Self.run(entered: entered, working: [entered])

        #expect(outcome.url == entered)
        #expect(outcome.failure == nil)
        #expect(outcome.tested == [entered])
    }

    // Not Found and Method Not Allowed.
    @Test(arguments: [404, 405])
    func aBaseURLPassesWithThePathAddedWhenTheServerHasNoSuchRoute(status: Int) async {
        let outcome = await Self.run(
            entered: "https://example.com/v1", working: ["https://example.com/v1/chat/completions"], status: status)

        #expect(outcome.url == "https://example.com/v1/chat/completions")
        #expect(outcome.failure == nil)
        #expect(outcome.tested == ["https://example.com/v1", "https://example.com/v1/chat/completions"])
    }

    // A rejected key, a rate limit, a server error or no answer says nothing about the route.
    @Test(arguments: [401, 403, 429, 500, 503, nil] as [Int?])
    func theBaseURLFormIsNotTriedAfterAnyOtherFailure(status: Int?) async {
        let outcome = await Self.run(
            entered: "https://example.com/v1", working: ["https://example.com/v1/chat/completions"], status: status)

        #expect(outcome.url == "https://example.com/v1")
        #expect(outcome.failure == "failed at https://example.com/v1")
        #expect(outcome.tested == ["https://example.com/v1"])
    }

    @Test func theFailureOfTheEnteredURLIsReportedWhenBothFail() async {
        let outcome = await Self.run(entered: "https://example.com/v1", working: [])

        #expect(outcome.url == "https://example.com/v1")
        #expect(outcome.failure == "failed at https://example.com/v1")
        #expect(outcome.tested == ["https://example.com/v1", "https://example.com/v1/chat/completions"])
    }

    @Test func aFullEndpointThatFailsIsTestedOnce() async {
        let entered = "https://example.com/v1/chat/completions"
        let outcome = await Self.run(entered: entered, working: [])

        #expect(outcome.url == entered)
        #expect(outcome.failure == "failed at \(entered)")
        #expect(outcome.tested == [entered])
    }

    @Test func aCancelledTestDoesNotTryTheBaseURLForm() async {
        let task = Task {
            var tested: [String] = []
            _ = await ChatCompletionsEndpoint.firstPassing(entered: "https://example.com/v1") { url in
                tested.append(url)
                withUnsafeCurrentTask { $0?.cancel() }
                return (.failure(message: "Not Found"), 404)
            }
            return tested
        }

        #expect(await task.value == ["https://example.com/v1"])
    }
}

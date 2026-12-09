import Testing
@testable import VoiceInk

struct OpenRouterProviderTests {
    // The test target does not link LLMkit, so these tests exercise the pure routing,
    // prompt-formatting, and status-code helpers directly.

    @Test func vocabularyModeSelectsKeytermsWhenSupported() {
        let mode = OpenRouterProvider.vocabularyMode(
            supportsKeyterms: true,
            maxKeyterms: 100,
            terms: ["VoiceInk", "OpenRouter"]
        )
        #expect(mode == .keyterms(maxItems: 100))
    }

    @Test func vocabularyModeFallsBackToPromptWhenKeytermsUnsupported() {
        let mode = OpenRouterProvider.vocabularyMode(
            supportsKeyterms: false,
            maxKeyterms: nil,
            terms: ["VoiceInk"]
        )
        #expect(mode == .prompt)
    }

    @Test func vocabularyModeReturnsNoneForBlankVocabulary() {
        #expect(OpenRouterProvider.vocabularyMode(supportsKeyterms: true, maxKeyterms: 1_000, terms: []) == .none)
        #expect(OpenRouterProvider.vocabularyMode(supportsKeyterms: true, maxKeyterms: 1_000, terms: ["  ", "\n"]) == .none)
        #expect(OpenRouterProvider.vocabularyMode(supportsKeyterms: false, maxKeyterms: nil, terms: [""]) == .none)
    }

    @Test func vocabularyPromptTrimsAndRespectsGroqByteCap() {
        let prompt = OpenRouterProvider.vocabularyPrompt(from: ["  VoiceInk ", "", "OpenRouter"])
        #expect(prompt == "VoiceInk, OpenRouter")

        let longTerms = (0..<200).map { "한국어단어\($0)" }
        let bounded = OpenRouterProvider.vocabularyPrompt(from: longTerms)
        #expect(bounded != nil)
        #expect((bounded?.utf8.count ?? 0) <= 896)
    }

    @Test func retriesWithoutKeytermsOnlyOnBadRequestWhenKeytermsWereSent() {
        #expect(OpenRouterProvider.shouldRetryWithoutKeyterms(statusCode: 400, sentKeyterms: true))
        #expect(!OpenRouterProvider.shouldRetryWithoutKeyterms(statusCode: 400, sentKeyterms: false))
        #expect(!OpenRouterProvider.shouldRetryWithoutKeyterms(statusCode: 401, sentKeyterms: true))
        #expect(!OpenRouterProvider.shouldRetryWithoutKeyterms(statusCode: 500, sentKeyterms: true))
        #expect(!OpenRouterProvider.shouldRetryWithoutKeyterms(
            after: CloudTranscriptionError.noTranscriptionReturned,
            sentKeyterms: true
        ))
    }
}

import Testing
@testable import VoiceInk

@MainActor
struct EmptyTranscriptRecoveryTests {
    @Test func retriesWithUltraFirst() throws {
        let retry = EmptyTranscriptRecovery.retryModel(
            excluding: try model("nemotron-multilingual-0.6b"), language: "de", isDownloaded: { _ in true })
        #expect(retry?.name == "parakeet-ultra")
    }

    @Test(arguments: ["en-US", "fr-FR"])
    func acceptsRegionalLanguageTags(language: String) throws {
        let retry = EmptyTranscriptRecovery.retryModel(
            excluding: try model("ggml-large-v3-turbo"), language: language, isDownloaded: { _ in true })
        #expect(retry?.name == "parakeet-ultra")
    }

    @Test func neverRetriesWithTheModelThatReturnedNothing() throws {
        let retry = EmptyTranscriptRecovery.retryModel(
            excluding: try model("parakeet-ultra"), language: "auto", isDownloaded: { _ in true })
        #expect(retry?.name == "parakeet-tdt-0.6b-v3")
    }

    @Test func skipsModelsThatAreNotDownloaded() throws {
        let retry = EmptyTranscriptRecovery.retryModel(
            excluding: try model("parakeet-ultra"), language: "en", isDownloaded: { $0 == "parakeet-ultra" })
        #expect(retry == nil)
    }

    @Test func skipsModelsThatDoNotSupportTheLanguage() throws {
        let retry = EmptyTranscriptRecovery.retryModel(
            excluding: try model("ggml-large-v3-turbo"), language: "ja", isDownloaded: { _ in true })
        #expect(retry == nil)
    }

    private func model(_ name: String) throws -> any TranscriptionModel {
        try #require(TranscriptionModelRegistry.models.first { $0.name == name })
    }
}

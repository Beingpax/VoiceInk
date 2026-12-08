import Testing
@testable import VoiceInk

struct CohereTranscribeNanoTests {
    private func nano() throws -> any TranscriptionModel {
        try #require(TranscriptionModelRegistry.models.first { $0.name == "cohere-transcribe-2.0-nano" })
    }

    @Test func registryEntryRoutesToTheCohereKind() throws {
        let model = try nano()
        #expect(model.provider == .fluidAudio)
        #expect(FluidAudioModelManager.isCohereNanoModel(named: model.name))
        #expect(!FluidAudioModelManager.isCohereNanoModel(named: "cohere-transcribe"))
    }

    @Test func languagesAreTheFourteenCohereLanguagesPlusAutoDetect() throws {
        let codes = Set(try nano().supportedLanguages.keys)
        #expect(codes == ["auto", "ar", "de", "el", "en", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt", "vi", "zh"])
    }

    @Test func unsupportedLanguageFallsBackToAutoDetect() throws {
        let model = try nano()
        #expect(TranscriptionLanguageSupport.validLanguageOrFallback("hi", for: model) == "auto")
        #expect(TranscriptionLanguageSupport.validLanguageOrFallback("ja", for: model) == "ja")
    }

    @Test func realtimeIsNeverEnabled() throws {
        let model = try nano()
        #expect(!TranscriptionRealtimeSupport.isAvailable(for: model))
        #expect(!TranscriptionRealtimeSupport.isEnabled(for: model, modeValue: true))

        let unified = try #require(TranscriptionModelRegistry.models.first { $0.name == "parakeet-unified-0.6b" })
        #expect(TranscriptionRealtimeSupport.isEnabled(for: unified, modeValue: true))
    }

    @Test func catalogShowsCohereOnTheFluidAudioEngine() throws {
        let family = LocalModelFamily(model: try nano())
        #expect(family.publisher.hasPrefix("Cohere"))
        #expect(family.engineName == "FluidAudio")
    }
}

import Testing
@testable import VoiceInk

struct ParakeetPaddingTests {
    @Test(arguments: [4_800, 15_999, 16_000, 224_000])
    func appendsOneSecondWithinOneChunk(sampleCount: Int) {
        let samples = [Float](repeating: 0.25, count: sampleCount)
        let padded = FluidAudioTranscriptionService.paddedWithTrailingSilence(samples)

        #expect(padded.count == sampleCount + 16_000)
        #expect(padded.prefix(sampleCount).elementsEqual(samples))
        #expect(padded.suffix(16_000).allSatisfy { $0 == 0 })
    }

    @Test(arguments: [0, 1, 4_799, 224_001, 240_001])
    func preservesShortOrOverLimitInput(sampleCount: Int) {
        let samples = [Float](repeating: 0.25, count: sampleCount)
        #expect(FluidAudioTranscriptionService.paddedWithTrailingSilence(samples) == samples)
    }
}

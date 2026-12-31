import Foundation
import Testing
@testable import VoiceInk

@MainActor
struct AudioRestorationTests {
    /// What the two steps were asked to wait, in the order they ran.
    private func steps(delay: TimeInterval, unmuteWaited: Bool) async -> [String] {
        var calls: [String] = []
        await Recorder.restoreAudio(
            delay: delay,
            unmute: { calls.append("unmute after \($0)"); return unmuteWaited },
            resume: { calls.append("resume after \($0)") }
        )
        return calls
    }

    @Test func whenUnmutingWaitedForTheDelayResumingDoesNotWaitAgain() async {
        #expect(await steps(delay: 2, unmuteWaited: true) == ["unmute after 2.0", "resume after 0.0"])
    }

    @Test func withNothingToUnmuteResumingWaitsForTheDelay() async {
        #expect(await steps(delay: 2, unmuteWaited: false) == ["unmute after 2.0", "resume after 2.0"])
    }

    @Test func withoutADelayNeitherStepWaits() async {
        #expect(await steps(delay: 0, unmuteWaited: true) == ["unmute after 0.0", "resume after 0.0"])
        #expect(await steps(delay: 0, unmuteWaited: false) == ["unmute after 0.0", "resume after 0.0"])
    }
}

import Testing
@testable import VoiceInk

struct MediaControllerDuckingTests {
    private func isClose(_ lhs: Float32, _ rhs: Float32) -> Bool {
        abs(lhs - rhs) < 1e-6
    }

    @Test func reducedVolumeKeepsShareOfCurrentVolume() {
        #expect(isClose(MediaController.reducedVolume(from: 0.5, keeping: 0.2), 0.1))
        #expect(isClose(MediaController.reducedVolume(from: 0, keeping: 0.2), 0))
        #expect(isClose(MediaController.reducedVolume(from: 0.5, keeping: 1), 0.5))
    }

    @Test func recordingVolumeIsClampedToValidRange() {
        #expect(MediaController.clampedRecordingVolume(1.5) == 1)
        #expect(MediaController.clampedRecordingVolume(-0.2) == 0)
        #expect(MediaController.clampedRecordingVolume(.nan) == 0)
        #expect(isClose(MediaController.reducedVolume(from: 0.5, keeping: 2), 0.5))
    }

    @Test func appliedLevelsKeepReadBackOnlyWhenItDiffers() {
        #expect(MediaController.appliedLevels(target: 0.06, readBack: 0.0625) == [0.06])
        #expect(MediaController.appliedLevels(target: 0.06, readBack: 0.07) == [0.06, 0.07])
        #expect(MediaController.appliedLevels(target: 0.06, readBack: 0.3) == [0.06, 0.3])
        #expect(MediaController.appliedLevels(target: 0.06, readBack: 0.06) == [0.06])
        #expect(MediaController.appliedLevels(target: 0.06, readBack: nil) == [0.06])
    }

    @Test func smallestManualStepCountsAsManualChange() {
        #expect(MediaController.isUnchanged(current: 0.1, applied: [0.1]))
        #expect(MediaController.isUnchanged(current: 0.0625, applied: [0.06, 0.0625]))
        #expect(!MediaController.isUnchanged(current: 0.1 + 1.0 / 64, applied: [0.1]))
        #expect(!MediaController.isUnchanged(current: 0.14, applied: [0.1]))
        #expect(!MediaController.isUnchanged(current: 0.1, applied: [0.14]))
    }

    @Test func repeatedRecordingUsesSavedOriginalUnlessUserMovedVolume() {
        let unchanged = MediaController.relowerDecision(current: 0.1, original: 0.5, applied: [0.1], keptVolume: 0.5)
        #expect(isClose(unchanged.original, 0.5) && isClose(unchanged.target, 0.25))

        let changed = MediaController.relowerDecision(current: 0.8, original: 0.5, applied: [0.1], keptVolume: 0.2)
        #expect(isClose(changed.original, 0.8) && isClose(changed.target, 0.16))

        let muted = MediaController.relowerDecision(current: 0.1, original: 0.5, applied: [0.1], keptVolume: 0)
        #expect(isClose(muted.original, 0.5) && isClose(muted.target, 0))
    }
}

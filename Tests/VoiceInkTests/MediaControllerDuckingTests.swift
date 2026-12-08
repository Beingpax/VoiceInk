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

    @Test func appliedVolumeTrustsReadBackOnlyNearTarget() {
        #expect(isClose(MediaController.acceptedApplied(readBack: 0.0625, target: 0.06), 0.0625))
        #expect(isClose(MediaController.acceptedApplied(readBack: nil, target: 0.06), 0.06))
        #expect(isClose(MediaController.acceptedApplied(readBack: 0.3, target: 0.06), 0.06))
    }

    @Test func volumeKeyStepCountsAsManualChange() {
        #expect(MediaController.isUnchanged(current: 0.1, applied: 0.149))
        #expect(!MediaController.isUnchanged(current: 0.1, applied: 0.1625))
        #expect(!MediaController.isUnchanged(current: 0.2, applied: 0.1))
        #expect(!MediaController.isUnchanged(current: 0.1, applied: 0.2))
    }

    @Test func repeatedRecordingRelowersOnlyAfterManualChange() {
        #expect(MediaController.relowerDecision(current: 0.1, applied: 0.1, keptVolume: 0.2) == nil)

        let changed = MediaController.relowerDecision(current: 0.8, applied: 0.1, keptVolume: 0.2)
        #expect(changed.map { isClose($0.original, 0.8) && isClose($0.target, 0.16) } == true)

        let fullReduction = MediaController.relowerDecision(current: 0.5, applied: 0.1, keptVolume: 0)
        #expect(fullReduction.map { isClose($0.original, 0.5) && isClose($0.target, 0) } == true)
    }
}

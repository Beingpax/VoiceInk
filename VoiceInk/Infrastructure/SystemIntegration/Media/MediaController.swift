import AudioToolbox
import CoreAudio
import Foundation
import os

@MainActor
final class MediaController: ObservableObject {

    static let shared = MediaController()

    private enum OwnedChange {
        case muted
        /// `applied` holds the requested level and, when it differs, the level the device reported back.
        case lowered(original: Float32, applied: [Float32])
    }

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "MediaController")

    // Keep responsibility across rapid recordings, including output-device changes.
    private var ownedDevices: [AudioDeviceID: OwnedChange] = [:]
    private var recordingSessionID = UUID()

    @Published var isSystemMuteEnabled: Bool = UserDefaults.standard.bool(forKey: "isSystemMuteEnabled") {
        didSet { UserDefaults.standard.set(isSystemMuteEnabled, forKey: "isSystemMuteEnabled") }
    }

    /// Share of the original output volume kept while recording: 0 mutes, 1 leaves audio untouched.
    @Published var systemAudioRecordingVolume: Double = UserDefaults.standard.double(forKey: "systemAudioRecordingVolume") {
        didSet { UserDefaults.standard.set(systemAudioRecordingVolume, forKey: "systemAudioRecordingVolume") }
    }

    @Published var audioResumptionDelay: Double = UserDefaults.standard.double(forKey: "audioResumptionDelay") {
        didSet { UserDefaults.standard.set(audioResumptionDelay, forKey: "audioResumptionDelay") }
    }

    private init() {}

    func beginRecordingSession(sessionID: UUID) {
        // Invalidate delayed restoration before the recorder's 220 ms mute delay.
        recordingSessionID = sessionID
    }

    func muteSystemAudio(sessionID: UUID) -> Bool {
        guard sessionID == recordingSessionID, !Task.isCancelled, isSystemMuteEnabled else { return false }
        guard let deviceID = getDefaultOutputDevice() else { return false }
        let keptVolume = Self.clampedRecordingVolume(systemAudioRecordingVolume)

        // Keep the original change until it is restored, so the next stop knows what to undo.
        if let owned = ownedDevices[deviceID] {
            return reapply(owned, deviceID: deviceID, keptVolume: keptVolume)
        }

        guard keptVolume < 1 else { return true }
        if keptVolume > 0 {
            if isSystemAudioMuted(deviceID: deviceID) == true { return true }
            if lowerVolume(deviceID: deviceID, keptVolume: keptVolume) { return true }
            logger.warning("Volume reduction unavailable for deviceID=\(deviceID, privacy: .public), muting instead")
        }
        return mute(deviceID: deviceID)
    }

    func unmuteSystemAudio(sessionID: UUID) async {
        guard sessionID == recordingSessionID, !Task.isCancelled, !ownedDevices.isEmpty else { return }
        let delay = audioResumptionDelay
        if delay > 0 {
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                return
            }
        }
        guard sessionID == recordingSessionID, !Task.isCancelled else { return }

        // Restore the devices we actually changed, rather than the current default.
        // Restore ownership even if the preference was disabled during recording.
        for (deviceID, owned) in ownedDevices {
            if restore(owned, deviceID: deviceID) {
                ownedDevices.removeValue(forKey: deviceID)
            }
        }
    }

    // MARK: - Ducking decisions

    /// Below the smallest manual volume step (Option-Shift, 1/64), so only float noise is ignored.
    nonisolated static let volumeTolerance: Float32 = 0.005

    nonisolated static func clampedRecordingVolume(_ volume: Double) -> Double {
        volume.isFinite ? min(max(volume, 0), 1) : 0
    }

    nonisolated static func reducedVolume(from original: Float32, keeping keptVolume: Double) -> Float32 {
        min(max(original * Float32(clampedRecordingVolume(keptVolume)), 0), 1)
    }

    /// Devices round to their own steps and may apply a write late, so both the request and the read-back count as ours.
    nonisolated static func appliedLevels(target: Float32, readBack: Float32?) -> [Float32] {
        guard let readBack, abs(readBack - target) > volumeTolerance else { return [target] }
        return [target, readBack]
    }

    nonisolated static func isUnchanged(current: Float32, applied: [Float32]) -> Bool {
        applied.contains { abs(current - $0) <= volumeTolerance }
    }

    /// Starts from the saved original unless the user moved the volume since we lowered it.
    nonisolated static func relowerDecision(
        current: Float32, original: Float32, applied: [Float32], keptVolume: Double
    ) -> (original: Float32, target: Float32) {
        let base = isUnchanged(current: current, applied: applied) ? original : current
        return (base, reducedVolume(from: base, keeping: keptVolume))
    }

    // MARK: - Applying and restoring

    private func mute(deviceID: AudioDeviceID) -> Bool {
        guard let currentlyMuted = isSystemAudioMuted(deviceID: deviceID) else { return false }
        // A device already muted by the user is never added to our ownership.
        guard !currentlyMuted else { return true }
        guard setSystemMuted(true, deviceID: deviceID) else { return false }
        ownedDevices[deviceID] = .muted
        return true
    }

    private func lowerVolume(deviceID: AudioDeviceID, keptVolume: Double) -> Bool {
        guard let original = getVolume(deviceID: deviceID) else { return false }
        return applyLoweredVolume(original: original, keptVolume: keptVolume, deviceID: deviceID)
    }

    private func applyLoweredVolume(original: Float32, keptVolume: Double, deviceID: AudioDeviceID) -> Bool {
        let target = Self.reducedVolume(from: original, keeping: keptVolume)
        guard setVolume(target, deviceID: deviceID) else { return false }
        let applied = Self.appliedLevels(target: target, readBack: getVolume(deviceID: deviceID))
        ownedDevices[deviceID] = .lowered(original: original, applied: applied)
        return true
    }

    /// The user may have unmuted or changed the volume between a recording and its delayed restore.
    private func reapply(_ owned: OwnedChange, deviceID: AudioDeviceID, keptVolume: Double) -> Bool {
        switch owned {
        case .muted:
            guard let currentlyMuted = isSystemAudioMuted(deviceID: deviceID) else { return false }
            return currentlyMuted || setSystemMuted(true, deviceID: deviceID)
        case .lowered(let original, let applied):
            guard let current = getVolume(deviceID: deviceID) else { return false }
            let decision = Self.relowerDecision(
                current: current, original: original, applied: applied, keptVolume: keptVolume)
            return applyLoweredVolume(original: decision.original, keptVolume: keptVolume, deviceID: deviceID)
        }
    }

    private func restore(_ owned: OwnedChange, deviceID: AudioDeviceID) -> Bool {
        switch owned {
        case .muted:
            return setSystemMuted(false, deviceID: deviceID)
        case .lowered(let original, let applied):
            guard let current = getVolume(deviceID: deviceID) else { return false }
            // Keep a volume the user picked during recording.
            guard Self.isUnchanged(current: current, applied: applied) else { return true }
            return setVolume(original, deviceID: deviceID)
        }
    }

    // MARK: - CoreAudio

    private func getDefaultOutputDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var propertySize = UInt32(MemoryLayout<AudioDeviceID>.size)

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &propertySize,
            &deviceID
        )

        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    private func isSystemAudioMuted(deviceID: AudioDeviceID) -> Bool? {
        var muted: UInt32 = 0
        var propertySize = UInt32(MemoryLayout<UInt32>.size)

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )

        if !AudioObjectHasProperty(deviceID, &address) {
            address.mElement = 0
            if !AudioObjectHasProperty(deviceID, &address) { return nil }
        }

        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &propertySize, &muted)
        return status == noErr ? muted != 0 : nil
    }

    private func setSystemMuted(_ muted: Bool, deviceID: AudioDeviceID) -> Bool {
        var muteValue: UInt32 = muted ? 1 : 0
        let propertySize = UInt32(MemoryLayout<UInt32>.size)

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )

        if !AudioObjectHasProperty(deviceID, &address) {
            address.mElement = 0
            if !AudioObjectHasProperty(deviceID, &address) { return false }
        }

        var isSettable: DarwinBoolean = false
        var status = AudioObjectIsPropertySettable(deviceID, &address, &isSettable)
        if status != noErr || !isSettable.boolValue { return false }

        status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, propertySize, &muteValue)
        return status == noErr
    }

    private func volumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func getVolume(deviceID: AudioDeviceID) -> Float32? {
        var volume: Float32 = 0
        var propertySize = UInt32(MemoryLayout<Float32>.size)
        var address = volumeAddress()
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }

        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &propertySize, &volume)
        return status == noErr ? volume : nil
    }

    private func setVolume(_ volume: Float32, deviceID: AudioDeviceID) -> Bool {
        var newValue = min(max(volume, 0), 1)
        let propertySize = UInt32(MemoryLayout<Float32>.size)
        var address = volumeAddress()
        guard AudioObjectHasProperty(deviceID, &address) else { return false }

        var isSettable: DarwinBoolean = false
        var status = AudioObjectIsPropertySettable(deviceID, &address, &isSettable)
        if status != noErr || !isSettable.boolValue { return false }

        status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, propertySize, &newValue)
        return status == noErr
    }
}

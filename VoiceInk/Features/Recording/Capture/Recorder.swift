import AVFoundation
import AppKit
import Combine
import CoreAudio
import Foundation
import os

@MainActor
class Recorder: NSObject, ObservableObject {
    var recorder: (any RecordingHardware)? {
        didSet { preRollPress.bind(recorder) }
    }
    nonisolated let preRollPress = RecordingPreRollPress()
    let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "Recorder")
    let deviceManager: AudioDeviceManager
    private let defaults: UserDefaults
    private let isMicrophoneAuthorized: @MainActor () -> Bool
    private var isPreRollObserverAvailable: @MainActor () -> Bool
    @Published private(set) var hasPreRollObserver = false
    private var lifecycleCancellable: AnyCancellable?
    private var keepReadyCancellable: AnyCancellable?
    private var permissionCheckCancellable: AnyCancellable?
    private var observerAvailabilityCancellable: AnyCancellable?
    private var meetingStartCancellable: AnyCancellable?
    private var isSystemSleeping = false
    private var inputMeteringIDs = Set<UUID>()
    var recordingDeviceChangeObserver: NSObjectProtocol?
    var recordingDeviceNotificationTask: Task<Void, Never>?
    private let mediaController = MediaController.shared
    private let playbackController = PlaybackController.shared
    /// Dedicated serial queue for hardware setup.
    let audioSetupQueue = DispatchQueue(label: "com.prakashjoshipax.voiceink.audioSetup", qos: .userInitiated)
    private let recordingAudioActionDelayNanoseconds: UInt64 = 220_000_000
    private var audioMuteTask: Task<Void, Never>?
    private var mediaPauseTask: Task<Void, Never>?
    private var audioRestorationTask: Task<Void, Never>?
    private var playbackSessionID: UUID?
    private var recordingStartID: UUID?
    private var hasStoppedRecording = false
    private let recordingFinalization = RecordingFinalization()
    private(set) var recordingError: Error?
    var firstAudioTimestampNanoseconds: UInt64? { recorder?.firstAudioTimestampNanoseconds }
    var preRollStartNanoseconds: UInt64? { recorder?.preRollStartNanoseconds }
    private let smoothedValuesLock = NSLock()
    private var smoothedAverage: Float = 0
    private var smoothedPeak: Float = 0
    /// True while a dictation's input has delivered no usable level; never stops the recording.
    @Published private(set) var isInputSilent = false
    private let inputSignalMonitoring: InputSignalMonitoring
    private var inputSignalTask: Task<Void, Never>?
    private let meetingCoordinator: (any DictationMeetingCoordinating)?
    private let outputEffects: RecordingOutputEffects
    private var isDictationCapture = false

    /// Audio chunk callback for streaming. Can be updated while recording;
    /// changes are forwarded to the live CoreAudioRecorder.
    var onAudioChunk: ((_ data: Data) -> Void)? {
        didSet { recorder?.onAudioChunk = onAudioChunk }
    }

    enum RecorderError: Error {
        case couldNotStartRecording
        case noUsableMicrophone(internalMicrophoneBlockedByClosedLid: Bool)
        case audioSystemNotRunning
    }

    init(
        hardware: (any RecordingHardware)? = nil, deviceManager: AudioDeviceManager = .shared,
        defaults: UserDefaults = .standard,
        isMicrophoneAuthorized: @escaping @MainActor () -> Bool = {
            AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        },
        isPreRollObserverAvailable: @escaping @MainActor () -> Bool = { false },
        inputSignalMonitoring: InputSignalMonitoring = InputSignalMonitoring(),
        meetingCoordinator: (any DictationMeetingCoordinating)? = MeetingRecorder.shared,
        outputEffects: RecordingOutputEffects = .system
    ) {
        self.deviceManager = deviceManager
        self.meetingCoordinator = meetingCoordinator
        self.outputEffects = outputEffects
        self.inputSignalMonitoring = inputSignalMonitoring
        self.defaults = defaults
        self.isMicrophoneAuthorized = isMicrophoneAuthorized
        self.isPreRollObserverAvailable = isPreRollObserverAvailable
        recorder = hardware
        super.init()
        preRollPress.bind(hardware)
        lifecycleCancellable = LifecycleObserver.shared.publisher(
            for: [.audioDeviceChanged, .systemWillSleep, .systemDidWake, .applicationDidBecomeActive]
        ).sink { [weak self] event in
            Task { @MainActor in
                self?.handleLifecycleEvent(event)
            }
        }
        keepReadyCancellable = defaults.publisher(for: \.keepMicrophoneReady, options: [.new])
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.updateIdleCapture(reason: "setting")
                }
            }
        meetingStartCancellable = NotificationCenter.default.publisher(for: MeetingRecorder.willStartNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.releaseOutputEffectsForMeeting() }
            }
        observerAvailabilityCancellable = NotificationCenter.default.publisher(for: ShortcutMonitor.captureAvailabilityDidChange)
            .sink { [weak self] _ in
                Task { @MainActor in self?.updateIdleCapture(reason: "shortcut-observer") }
            }
        setupRecordingDeviceChangeObserver()
        schedulePrepareForCurrentDevice(reason: "init")
        updateIdleCapture(reason: "init")
    }

    func startMicrophoneTest(toOutputFile url: URL) async throws {
        try await startRecording(toOutputFile: url, applyRecordingEffects: false, monitorsInputSignal: false)
    }

    func setPreRollObserverProvider(_ provider: @escaping @MainActor () -> Bool) {
        isPreRollObserverAvailable = provider
        updateIdleCapture(reason: "observer-provider")
    }

    /// Retains idle pre-roll for a press until its recording starts; a no-op unless the microphone is kept ready.
    func holdPreRoll(forPressAt pressNanoseconds: UInt64) {
        recorder?.holdPreRoll(forPressAt: pressNanoseconds)
    }

    func startRecording(
        toOutputFile url: URL, applyRecordingEffects: Bool = true, monitorsInputSignal: Bool = true,
        preRollPressNanoseconds: UInt64? = nil
    ) async throws {
        await recordingFinalization.waitUntilFinished()
        try Task.checkCancellation()
        stopInputSignalMonitoring()
        recordingError = nil
        let resolution = deviceManager.resolveCurrentRecordingDevice()
        guard var deviceID = resolution.deviceID else {
            onAudioChunk = nil
            throw RecorderError.noUsableMicrophone(
                internalMicrophoneBlockedByClosedLid: resolution.internalMicrophoneBlockedByClosedLid
            )
        }

        deviceManager.beginRecordingSetup(deviceID: deviceID)

        let playbackSessionID = playbackController.beginRecordingSession()
        self.playbackSessionID = playbackSessionID
        recordingStartID = playbackSessionID
        hasStoppedRecording = false
        mediaController.beginRecordingSession(sessionID: playbackSessionID)
        audioRestorationTask?.cancel()
        audioRestorationTask = nil
        // Effects mark a dictation; the microphone test applies none and is not one.
        isDictationCapture = applyRecordingEffects
        if applyRecordingEffects { meetingCoordinator?.dictationCaptureBegan() }
        if applyRecordingEffects, meetingCoordinator?.suppressesDictationOutputEffects != true {
            pauseMedia(sessionID: playbackSessionID)
            quietSystemAudio(sessionID: playbackSessionID)
        }

        let coreAudioRecorder = recorder ?? CoreAudioRecorder()
        coreAudioRecorder.onAudioChunk = onAudioChunk
        recorder = coreAudioRecorder

        hasPreRollObserver = isPreRollObserverAvailable()
        let canUsePreRoll = defaults.keepMicrophoneReady && hasPreRollObserver
        if !canUsePreRoll {
            audioSetupQueue.async { coreAudioRecorder.stopIdleCapture() }
        }

        do {
            do {
                try await startHardwareRecording(
                    coreAudioRecorder, to: url, deviceID: deviceID,
                    preRollPressNanoseconds: canUsePreRoll ? preRollPressNanoseconds : nil
                )
            } catch {
                guard recordingStartID == playbackSessionID else { throw CancellationError() }
                let retryResolution = deviceManager.resolveCurrentRecordingDevice(excluding: deviceID)
                guard deviceManager.isClamshellClosed,
                    deviceManager.isInternalMicrophone(deviceID),
                    let fallbackDeviceID = retryResolution.deviceID
                else {
                    throw error
                }

                deviceID = fallbackDeviceID
                deviceManager.beginRecordingSetup(deviceID: fallbackDeviceID)
                try await startHardwareRecording(
                    coreAudioRecorder, to: url, deviceID: fallbackDeviceID, preRollPressNanoseconds: nil
                )
            }

            guard recordingStartID == playbackSessionID else { throw CancellationError() }
            deviceManager.recordingDidStart(deviceID: deviceID)
            showRecordingDeviceNotification(for: deviceID)
            resetAudioMeter()
            if monitorsInputSignal { startInputSignalMonitoring(coreAudioRecorder) }
        } catch {
            guard recordingStartID == playbackSessionID else { throw CancellationError() }
            logger.error(
                "Failed to start recording deviceID=\(deviceID, privacy: .public) file=\(url.lastPathComponent, privacy: .public) error=\(error, privacy: .public)"
            )
            await stopRecording()
            if CoreAudioRecorderError.isAudioSystemNotRunning(error) {
                throw RecorderError.audioSystemNotRunning
            }
            throw error
        }
    }

    func stopRecording() async {
        await finishRecording(releaseTail: nil, playStopTone: nil)
    }

    /// Plays the stop tone once muted or lowered output is restored, before paused media resumes.
    func stopRecording(playStopTone: @escaping @MainActor () -> Void) async {
        await finishRecording(releaseTail: nil, playStopTone: playStopTone)
    }

    /// Restores output and plays the release tone now, then keeps capturing through the tail.
    @discardableResult
    func stopRecording(
        after releaseTail: RecordingReleaseTail,
        playReleaseTone: @escaping @MainActor () -> Void,
        shouldEndTailEarly: @escaping @MainActor () -> Bool
    ) async -> RecordingReleaseTail.Outcome? {
        await finishRecording(
            releaseTail: (releaseTail, playReleaseTone, shouldEndTailEarly), playStopTone: nil
        )
    }

    private func finishRecording(
        releaseTail: (
            tail: RecordingReleaseTail,
            playTone: @MainActor () -> Void,
            shouldEndEarly: @MainActor () -> Bool
        )?,
        playStopTone: (@MainActor () -> Void)?
    ) async -> RecordingReleaseTail.Outcome? {
        guard let finalizationID = recordingFinalization.begin() else {
            await recordingFinalization.waitUntilFinished()
            return nil
        }
        defer { recordingFinalization.finish(finalizationID) }

        stopInputSignalMonitoring()
        recordingDeviceNotificationTask?.cancel()
        recordingDeviceNotificationTask = nil
        guard !hasStoppedRecording else { return nil }
        hasStoppedRecording = true
        recordingStartID = nil
        let playbackSessionID = self.playbackSessionID
        audioMuteTask?.cancel()
        audioMuteTask = nil
        mediaPauseTask?.cancel()
        mediaPauseTask = nil
        // Capture current recorder to stop it on the serial hardware queue.
        let currentRecorder = self.recorder

        var tailOutcome: RecordingReleaseTail.Outcome?
        if let releaseTail {
            restoreRecordingAudio(sessionID: playbackSessionID, afterOutputUnmuted: releaseTail.playTone)
            tailOutcome = await releaseTail.tail.waitForCapture(
                capturedThrough: { currentRecorder?.capturedThroughNanoseconds },
                shouldEndEarly: releaseTail.shouldEndEarly
            )
        }

        let failure = await withCheckedContinuation { continuation in
            audioSetupQueue.async {
                currentRecorder?.stopRecording()
                continuation.resume(returning: currentRecorder?.recordingError)
            }
        }
        if isDictationCapture {
            isDictationCapture = false
            meetingCoordinator?.dictationCaptureEnded()
        }
        guard self.playbackSessionID == playbackSessionID else { return tailOutcome }
        recordingError = failure
        onAudioChunk = nil

        resetAudioMeter()

        if releaseTail == nil {
            restoreRecordingAudio(sessionID: playbackSessionID, afterOutputUnmuted: playStopTone)
        }
        deviceManager.recordingDidStop()
        updateIdleCapture(reason: "recording-stopped")
        return tailOutcome
    }

    private func restoreRecordingAudio(
        sessionID: UUID?, afterOutputUnmuted: (@MainActor () -> Void)?
    ) {
        audioRestorationTask?.cancel()
        audioRestorationTask = Task { [mediaController, outputEffects] in
            if let sessionID {
                await outputEffects.restoreOutput(sessionID)
            }
            // A muted or lowered output must be audible before the release tone plays.
            if let afterOutputUnmuted {
                await mediaController.waitForLoweredOutputRestoration()
                if !Task.isCancelled { afterOutputUnmuted() }
            }
            if let sessionID {
                await outputEffects.resumeMedia(sessionID)
            }
        }
    }

    /// A meeting starting during a dictation cancels its pending effects and restores any it applied, so the call
    /// stays audible from the meeting's start.
    private func releaseOutputEffectsForMeeting() {
        guard isDictationCapture, !hasStoppedRecording, let playbackSessionID else { return }
        audioMuteTask?.cancel()
        audioMuteTask = nil
        mediaPauseTask?.cancel()
        mediaPauseTask = nil
        restoreRecordingAudio(sessionID: playbackSessionID, afterOutputUnmuted: nil)
    }

    private func quietSystemAudio(sessionID: UUID) {
        audioMuteTask?.cancel()
        audioMuteTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: self.recordingAudioActionDelayNanoseconds)
            guard !Task.isCancelled, self.meetingCoordinator?.suppressesDictationOutputEffects != true else { return }
            self.outputEffects.quietOutput(sessionID)
        }
    }

    private func pauseMedia(sessionID: UUID) {
        mediaPauseTask?.cancel()
        mediaPauseTask = Task { [weak self] in
            guard let self else { return }
            await self.outputEffects.pauseMedia(sessionID)
        }
    }

    private func schedulePrepareForCurrentDevice(reason: String) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return
        }

        let deviceID = deviceManager.getCurrentDevice()
        guard deviceID != 0 else {
            recorder?.teardown()
            return
        }

        let coreAudioRecorder = recorder ?? CoreAudioRecorder()
        coreAudioRecorder.onAudioChunk = onAudioChunk
        recorder = coreAudioRecorder

        let selectedChannels = deviceManager.selectedInputChannels(for: deviceID)
        audioSetupQueue.async { [logger] in
            do {
                try coreAudioRecorder.prepare(deviceID: deviceID, selectedInputChannels: selectedChannels)
            } catch {
                logger.warning(
                    "Recorder prepare failed reason=\(reason, privacy: .public) deviceID=\(deviceID, privacy: .public) error=\(error, privacy: .public)"
                )
            }
        }
    }

    func handleLifecycleEvent(_ event: LifecycleObserver.Event) {
        switch event {
        case .systemWillSleep:
            isSystemSleeping = true
            invalidatePreparedAudioUnit()
        case .systemDidWake:
            isSystemSleeping = false
            invalidatePreparedAudioUnit()
            updateIdleCapture(reason: "wake")
        case .audioDeviceChanged:
            // Idle capture follows the newly resolved input; a recording keeps its own switching path.
            if shouldOpenIdleMicrophone {
                updateIdleCapture(reason: "device-change")
            } else {
                invalidatePreparedAudioUnit()
            }
        case .applicationDidBecomeActive:
            updateIdleCapture(reason: "activation")
        case .displaysDidWake, .screenConfigurationChanged:
            break
        }
    }

    private var isIdleMicrophoneRequested: Bool {
        defaults.keepMicrophoneReady || !inputMeteringIDs.isEmpty
    }

    /// Keep Ready needs a shortcut observer for its pre-roll; a visible level meter only needs the open input.
    private var shouldOpenIdleMicrophone: Bool {
        guard !isSystemSleeping, isMicrophoneAuthorized() else { return false }
        return !inputMeteringIDs.isEmpty || defaults.keepMicrophoneReady && isPreRollObserverAvailable()
    }

    /// Opens the idle microphone so a visible level meter reads live input, until the lease ends.
    /// A recording start still closes it unless Keep Ready can use its pre-roll.
    func beginInputMetering() -> InputMeteringLease {
        let id = UUID()
        inputMeteringIDs.insert(id)
        updateIdleCapture(reason: "metering")
        return InputMeteringLease { [weak self] in self?.endInputMetering(id) }
    }

    private func endInputMetering(_ id: UUID) {
        guard inputMeteringIDs.remove(id) != nil else { return }
        updateIdleCapture(reason: "metering-ended")
    }

    /// Opens or closes the idle microphone; an open microphone is not an active recording.
    func updateIdleCapture(reason: String) {
        hasPreRollObserver = isPreRollObserverAvailable()
        // A recording owns the input; stopping it reconciles idle capture again.
        guard !deviceManager.isRecordingActive else { return }

        let deviceID = shouldOpenIdleMicrophone ? deviceManager.resolveCurrentRecordingDevice().deviceID : nil
        updatePermissionChecks(enabled: isIdleMicrophoneRequested && !isSystemSleeping && isMicrophoneAuthorized())
        guard let deviceID else {
            if let hardware = recorder {
                audioSetupQueue.async { hardware.stopIdleCapture() }
            }
            return
        }

        let hardware = recorder ?? CoreAudioRecorder()
        hardware.onAudioChunk = onAudioChunk
        recorder = hardware
        let selectedChannels = deviceManager.selectedInputChannels(for: deviceID)
        audioSetupQueue.async { [logger] in
            do {
                try hardware.startIdleCapture(deviceID: deviceID, selectedInputChannels: selectedChannels)
            } catch {
                logger.warning(
                    "Idle capture failed reason=\(reason, privacy: .public) deviceID=\(deviceID, privacy: .public) error=\(error, privacy: .public)"
                )
                hardware.invalidatePreparation()
            }
        }
    }

    /// Permission revocation and silent tap failures have no reliable change notification.
    private func updatePermissionChecks(enabled: Bool) {
        guard enabled else {
            permissionCheckCancellable = nil
            return
        }
        guard permissionCheckCancellable == nil else { return }
        permissionCheckCancellable = Timer.publish(every: 5, tolerance: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.updateIdleCapture(reason: "readiness-check")
            }
    }

    private func invalidatePreparedAudioUnit() {
        guard let coreAudioRecorder = recorder else { return }
        audioSetupQueue.async {
            coreAudioRecorder.invalidatePreparation()
        }
    }

    func audioMeterSnapshot() -> AudioMeter {
        guard let recorder else {
            return AudioMeter(averagePower: 0, peakPower: 0)
        }

        // Sample audio levels (thread-safe read)
        let averagePower = recorder.averagePower
        let peakPower = recorder.peakPower

        // Normalize values
        let minVisibleDb: Float = -60.0
        let maxVisibleDb: Float = 0.0

        let normalizedAverage: Float
        if averagePower < minVisibleDb {
            normalizedAverage = 0.0
        } else if averagePower >= maxVisibleDb {
            normalizedAverage = 1.0
        } else {
            normalizedAverage = (averagePower - minVisibleDb) / (maxVisibleDb - minVisibleDb)
        }

        let normalizedPeak: Float
        if peakPower < minVisibleDb {
            normalizedPeak = 0.0
        } else if peakPower >= maxVisibleDb {
            normalizedPeak = 1.0
        } else {
            normalizedPeak = (peakPower - minVisibleDb) / (maxVisibleDb - minVisibleDb)
        }

        // Apply EMA smoothing with thread-safe access
        smoothedValuesLock.lock()
        smoothedAverage = smoothedAverage * 0.6 + normalizedAverage * 0.4
        smoothedPeak = smoothedPeak * 0.6 + normalizedPeak * 0.4
        let audioMeter = AudioMeter(
            averagePower: Double(smoothedAverage),
            peakPower: Double(smoothedPeak)
        )
        smoothedValuesLock.unlock()

        return audioMeter
    }

    /// The meter the render callback last published. Never creates, prepares or opens the hardware.
    func inputLevelReading() -> MicrophoneLevelReading? {
        guard let recorder else { return nil }
        return MicrophoneLevelReading(
            peakDBFS: recorder.peakPower, capturedThroughNanoseconds: recorder.capturedThroughNanoseconds
        )
    }

    /// Polls the meters the render callback already publishes; detection never runs on that callback.
    private func startInputSignalMonitoring(_ hardware: any RecordingHardware) {
        let monitoring = inputSignalMonitoring
        inputSignalTask = Task { @MainActor [weak self] in
            var detector = NoInputSignalDetector(
                startedAt: DispatchTime.now().uptimeNanoseconds,
                quietDurationNanoseconds: monitoring.quietDurationNanoseconds
            )
            while !Task.isCancelled {
                guard let self else { return }
                detector.observe(
                    peakDBFS: hardware.peakPower, capturedThrough: hardware.capturedThroughNanoseconds,
                    inputID: self.deviceManager.activeRecordingDeviceID, at: DispatchTime.now().uptimeNanoseconds
                )
                if detector.isWarning != self.isInputSilent {
                    self.isInputSilent = detector.isWarning
                    if detector.isWarning {
                        self.logger.notice("Recording input delivers no usable level")
                        monitoring.announce(String(localized: "No sound. Pick another mic?"))
                    }
                }
                try? await Task.sleep(for: monitoring.pollInterval)
            }
        }
    }

    private func stopInputSignalMonitoring() {
        inputSignalTask?.cancel()
        inputSignalTask = nil
        isInputSilent = false
    }

    private func resetAudioMeter() {
        smoothedValuesLock.lock()
        smoothedAverage = 0
        smoothedPeak = 0
        smoothedValuesLock.unlock()
    }

    // MARK: - Cleanup

    deinit {
        inputSignalTask?.cancel()
        recordingDeviceNotificationTask?.cancel()
        audioMuteTask?.cancel()
        mediaPauseTask?.cancel()
        audioRestorationTask?.cancel()
        if let observer = recordingDeviceChangeObserver {
            deviceManager.notificationCenter.removeObserver(observer)
        }
        recorder?.teardown()
    }
}

/// What a dictation does to other audio while it records, behind one seam so a meeting's suppression is testable.
struct RecordingOutputEffects {
    var pauseMedia: @MainActor (UUID) async -> Void
    var quietOutput: @MainActor (UUID) -> Void
    /// Undoes only what that session applied, after the Resume Delay.
    var restoreOutput: @MainActor (UUID) async -> Void = { await MediaController.shared.restoreSystemAudio(sessionID: $0) }
    var resumeMedia: @MainActor (UUID) async -> Void = { await PlaybackController.shared.resumeMedia(sessionID: $0) }

    static let system = RecordingOutputEffects(
        pauseMedia: { await PlaybackController.shared.pauseMedia(sessionID: $0) },
        quietOutput: { sessionID in
            // Mute and Lower are exclusive; each call acts only when its behavior is selected.
            _ = MediaController.shared.muteSystemAudio(sessionID: sessionID)
            MediaController.shared.lowerSystemAudio(sessionID: sessionID)
        }
    )
}

struct InputSignalMonitoring {
    var pollInterval: Duration = .milliseconds(100)
    var quietDurationNanoseconds = NoInputSignalDetector.quietDurationNanoseconds
    var announce: @MainActor (String) -> Void = { message in
        guard let application = NSApp else { return }
        NSAccessibility.post(
            element: application, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }
}

struct AudioMeter: Equatable {
    let averagePower: Double
    let peakPower: Double
}

/// Keeps the idle microphone open for one level meter; ending it, or releasing it, closes that demand once.
@MainActor
final class InputMeteringLease {
    private var release: (@MainActor @Sendable () -> Void)?

    init(release: @escaping @MainActor @Sendable () -> Void) {
        self.release = release
    }

    func end() {
        release?()
        release = nil
    }

    deinit {
        guard let release else { return }
        Task { @MainActor in release() }
    }
}

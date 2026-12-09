import AVFoundation
import Atomics
import AudioToolbox
import CoreAudio
import Foundation
import os

// MARK: - Core Audio Recorder (AUHAL-based, does not change system default device)
final class CoreAudioRecorder: RecordingHardware, @unchecked Sendable {
    private final class InputBufferSlot: @unchecked Sendable {
        let samples: UnsafeMutablePointer<Float32>
        let capacitySamples: UInt32
        var frameCount: UInt32 = 0
        var channelCount: UInt32 = 0
        var sampleRate: Double = 0
        var endNanoseconds: UInt64 = 0

        init(capacitySamples: UInt32) {
            self.capacitySamples = capacitySamples
            self.samples = UnsafeMutablePointer<Float32>.allocate(capacity: Int(capacitySamples))
        }

        deinit {
            samples.deallocate()
        }
    }

    // MARK: - Properties

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "CoreAudioRecorder")

    private var audioUnit: AudioUnit?
    private var audioWriter: RecordingAudioWriter?
    private var processingFailure: Error?

    private var isRecording = false
    private var isCaptureRunning = false
    private var isAudioUnitInitialized = false
    private var currentDeviceID: AudioDeviceID = 0

    // Device format (what the hardware provides)
    private var deviceFormat = AudioStreamBasicDescription()
    private var captureChannelCount: UInt32 = 1
    private var captureChannelSelection = AudioInputChannelSelection(deviceChannelIndices: [])
    // Output format (16kHz mono PCM Int16 for transcription)
    private var outputFormat = AudioStreamBasicDescription()

    // Audio metering. Store bit patterns so the render callback never locks.
    private let averagePowerBits = ManagedAtomic<UInt32>(Float32(-160.0).bitPattern)
    private let peakPowerBits = ManagedAtomic<UInt32>(Float32(-160.0).bitPattern)

    var averagePower: Float {
        Float32(bitPattern: averagePowerBits.load(ordering: .relaxed))
    }

    var peakPower: Float {
        Float32(bitPattern: peakPowerBits.load(ordering: .relaxed))
    }

    // Pre-allocated render buffer (to avoid malloc in real-time callback)
    private var renderBuffer: UnsafeMutablePointer<Float32>?
    private var renderBufferSize: UInt32 = 0

    // Keep the render callback realtime-safe; processing is best-effort under sustained overload.
    private let audioProcessingQueue = DispatchQueue(
        label: "com.prakashjoshipax.voiceink.audioProcessing", qos: .userInitiated)
    private let audioProcessingQueueKey = DispatchSpecificKey<Void>()
    private let maxFramesPerRender: UInt32 = 4096
    private let inputRingSlotCount = 96
    private var inputBufferSlots: [InputBufferSlot] = []
    private var inputBufferCapacitySamples: UInt32 = 0
    private let inputWriteIndex = ManagedAtomic<UInt64>(0)
    private let inputReadIndex = ManagedAtomic<UInt64>(0)
    private let audioProcessingScheduled = ManagedAtomic(false)
    private let captureActive = ManagedAtomic(false)
    private let renderCallbacksInFlight = ManagedAtomic<UInt32>(0)
    private let firstAudioTimestamp = RecordingFirstAudioTimestamp()
    private let idleCaptureActive = ManagedAtomic(false)
    private let capturedThroughTimestamp = ManagedAtomic<UInt64>(0)
    private let hostTimeBase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()
    private let droppedInputBuffersBackpressure = ManagedAtomic<UInt64>(0)
    private let droppedInputBuffersCapacity = ManagedAtomic<UInt64>(0)
    // Idle capture history and the press it is held for; the buffer is owned by the processing queue.
    private var preRoll: PreRollBuffer?
    private let pendingPreRollPress = ManagedAtomic<UInt64>(0)
    private(set) var attachedPreRollDuration: TimeInterval = 0
    private(set) var preRollStartNanoseconds: UInt64?

    var firstAudioTimestampNanoseconds: UInt64? {
        firstAudioTimestamp.nanoseconds
    }

    var capturedThroughNanoseconds: UInt64? {
        let timestamp = capturedThroughTimestamp.load(ordering: .acquiring)
        return timestamp == 0 ? nil : timestamp
    }

    /// Called from the recorder processing queue with raw PCM data (16-bit, 16kHz, mono) for streaming.
    private let audioChunkLock = NSLock()
    private var _onAudioChunk: ((_ data: Data) -> Void)?
    var onAudioChunk: ((_ data: Data) -> Void)? {
        get {
            audioChunkLock.lock()
            defer { audioChunkLock.unlock() }
            return _onAudioChunk
        }
        set {
            audioChunkLock.lock()
            _onAudioChunk = newValue
            audioChunkLock.unlock()
        }
    }

    private var _onCaptureProgress: ((_ writtenFrames: Int, _ capturedEndNanoseconds: UInt64) -> Void)?
    var onCaptureProgress: ((_ writtenFrames: Int, _ capturedEndNanoseconds: UInt64) -> Void)? {
        get {
            audioChunkLock.lock()
            defer { audioChunkLock.unlock() }
            return _onCaptureProgress
        }
        set {
            audioChunkLock.lock()
            _onCaptureProgress = newValue
            audioChunkLock.unlock()
        }
    }

    // MARK: - Initialization

    init() {
        audioProcessingQueue.setSpecific(key: audioProcessingQueueKey, value: ())
    }

    deinit {
        teardown()
    }

    // MARK: - Public Interface

    /// Prepares AUHAL for the selected device without starting capture.
    func prepare(deviceID: AudioDeviceID, selectedInputChannels: [UInt32]? = nil) throws {
        if isRecording {
            return
        }

        try validateDevice(deviceID)

        if isPrepared(for: deviceID, selectedInputChannels: selectedInputChannels) {
            return
        }

        if audioUnit != nil {
            logger.notice("Rebuilding prepared audio input for device \(deviceID, privacy: .public): device or capture format changed")
        }
        teardownPreparedAudioUnit()
        currentDeviceID = deviceID

        logDeviceDetails(deviceID: deviceID)

        do {
            try createAudioUnit()

            try setInputDevice(deviceID)

            try configureFormats(selectedInputChannels: selectedInputChannels)

            try setupInputCallback()

            try initializeAudioUnit()
        } catch {
            teardownPreparedAudioUnit()
            throw error
        }
    }

    /// Discards an idle prepared AUHAL so the next recording creates a fresh connection.
    /// Active recordings keep their existing device-switching lifecycle.
    func invalidatePreparation() {
        guard !isRecording, audioUnit != nil else { return }

        teardownPreparedAudioUnit()
        currentDeviceID = 0
        resetMeters()
    }

    /// Starts recording from the specified device to the given URL (WAV format)
    func startRecording(
        toOutputFile url: URL, deviceID: AudioDeviceID, selectedInputChannels: [UInt32]? = nil
    ) throws {
        try startRecording(
            toOutputFile: url, deviceID: deviceID, selectedInputChannels: selectedInputChannels,
            preRollPressNanoseconds: nil
        )
    }

    /// Starts recording; idle capture on the same input contributes audio from up to one
    /// pre-roll window before `preRollPressNanoseconds`, ahead of the live input.
    func startRecording(
        toOutputFile url: URL, deviceID: AudioDeviceID, selectedInputChannels: [UInt32]?,
        preRollPressNanoseconds: UInt64?
    ) throws {
        // Stop any existing recording
        stopRecording()

        try prepare(deviceID: deviceID, selectedInputChannels: selectedInputChannels)

        do {
            attachedPreRollDuration = 0
            preRollStartNanoseconds = nil
            idleCaptureActive.store(false, ordering: .releasing)
            if preRollPressNanoseconds == nil
                || pendingPreRollPress.load(ordering: .acquiring) != preRollPressNanoseconds
            {
                let boundary = preRollPressNanoseconds ?? DispatchTime.now().uptimeNanoseconds
                if firstAudioTimestamp.nanoseconds.map({ $0 < boundary }) ?? true {
                    firstAudioTimestamp.arm(at: boundary)
                }
            }

            // The output file is per recording; the AUHAL setup above is reused.
            let attachedPreRoll = try withAudioProcessingQueue {
                if isCaptureRunning { processQueuedInputBuffers() }
                processingFailure = nil
                let writer = try RecordingAudioWriter(
                    url: url, sampleRate: deviceFormat.mSampleRate, channelCount: captureChannelCount
                )
                writer.onAudioChunk = { [weak self] data in self?.onAudioChunk?(data) }
                audioWriter = writer
                return try attachPreRoll(to: writer, pressNanoseconds: preRollPressNanoseconds)
            }
            pendingPreRollPress.store(0, ordering: .relaxed)
            capturedThroughTimestamp.store(0, ordering: .releasing)

            if isCaptureRunning {
                // Live input continues on the running unit; queued blocks follow the attached pre-roll.
                attachedPreRollDuration = attachedPreRoll
                isRecording = true
                logger.notice(
                    "🎙️ Recording started from idle capture with \(Int(attachedPreRoll * 1000), privacy: .public) ms of pre-roll"
                )
            } else {
                resetAudioProcessingState()
                try startAudioUnit()
                isRecording = true
            }
        } catch {
            isRecording = false
            captureActive.store(false, ordering: .releasing)
            closeOutputFile()
            teardownPreparedAudioUnit()
            throw error
        }
    }

    /// Keeps the input running while idle so a recording can include pre-roll. No file is written.
    func startIdleCapture(deviceID: AudioDeviceID, selectedInputChannels: [UInt32]?) throws {
        guard !isRecording else { return }
        try prepare(deviceID: deviceID, selectedInputChannels: selectedInputChannels)
        guard !isCaptureRunning else { return }

        withAudioProcessingQueue {
            preRoll = PreRollBuffer(sampleRate: deviceFormat.mSampleRate, channelCount: Int(captureChannelCount))
        }
        resetAudioProcessingState()
        do {
            try startAudioUnit()
        } catch {
            withAudioProcessingQueue { preRoll = nil }
            throw error
        }
        firstAudioTimestamp.disarm()
        idleCaptureActive.store(true, ordering: .releasing)
        logger.notice("🎙️ Idle capture started on device \(deviceID, privacy: .public)")
    }

    /// Closes idle capture and discards its history, keeping the prepared AUHAL.
    func stopIdleCapture() {
        guard !isRecording, isCaptureRunning, let unit = audioUnit else { return }
        idleCaptureActive.store(false, ordering: .releasing)
        firstAudioTimestamp.disarm()
        stopRunningAudioUnit(unit)
        drainAudioProcessingQueue()
        withAudioProcessingQueue {
            preRoll?.removeAll()
            preRoll = nil
            for slot in inputBufferSlots {
                slot.samples.update(repeating: 0, count: Int(slot.capacitySamples))
            }
        }
        renderBuffer?.update(repeating: 0, count: Int(renderBufferSize))
        pendingPreRollPress.store(0, ordering: .relaxed)
        resetMeters()
        logger.notice("🎙️ Idle capture stopped")
    }

    var isIdleCaptureRunning: Bool { isCaptureRunning && !isRecording }

    /// Retains idle audio from one window before `pressNanoseconds` until the recording starts.
    /// The hold lapses after `PreRollBuffer.pendingPressLimitNanoseconds`. Safe from any thread.
    func holdPreRoll(forPressAt pressNanoseconds: UInt64) {
        guard idleCaptureActive.load(ordering: .acquiring) else { return }
        if pendingPreRollPress.exchange(pressNanoseconds, ordering: .acquiringAndReleasing) != pressNanoseconds,
            firstAudioTimestamp.nanoseconds.map({ $0 < pressNanoseconds }) ?? true
        {
            firstAudioTimestamp.arm(at: pressNanoseconds)
        }
    }

    /// Stops the current recording
    func stopRecording() {
        guard isRecording || audioWriter != nil else {
            return
        }

        let wasRecording = isRecording
        isRecording = false
        firstAudioTimestamp.disarm()
        captureActive.store(false, ordering: .releasing)

        if wasRecording, let unit = audioUnit {
            stopRunningAudioUnit(unit)
        }

        drainAudioProcessingQueue()
        logDroppedInputBufferCounters(context: "stop")

        let writtenDuration = closeOutputFile()

        // Rebuild the input next time if too little audio was captured.
        if let writtenDuration, writtenDuration < 0.15 {
            logger.notice(
                "Recording captured less than 150 ms of audio; discarding the prepared audio input"
            )
            invalidatePreparation()
        }

        resetMeters()
    }

    /// Releases the prepared AUHAL and buffers. Use for app shutdown or hard recovery.
    func teardown() {
        stopRecording()
        teardownPreparedAudioUnit()
        currentDeviceID = 0
        resetMeters()
    }

    var recordingError: Error? {
        withAudioProcessingQueue { processingFailure }
    }

    var isCurrentlyRecording: Bool { isRecording }

    /// Switches to a new input device mid-recording without stopping the file write
    func switchDevice(to newDeviceID: AudioDeviceID, selectedInputChannels: [UInt32]? = nil) throws {
        guard isRecording, let unit = audioUnit else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        // Don't switch if it's the same device
        guard newDeviceID != currentDeviceID else { return }

        let oldDeviceID = currentDeviceID
        logger.notice(
            "🎙️ Switching recording device from \(oldDeviceID, privacy: .public) to \(newDeviceID, privacy: .public)")

        // Step 1: Stop the AudioUnit (but keep file open)
        captureActive.store(false, ordering: .releasing)
        var status = AudioOutputUnitStop(unit)
        if status != noErr {
            logger.warning("🎙️ Warning: AudioOutputUnitStop returned \(status, privacy: .public)")
        }

        waitForRenderCallbacksToFinish()
        drainAudioProcessingQueue()
        logDroppedInputBufferCounters(context: "device-switch")

        // Step 2: Uninitialize to allow reconfiguration
        status = AudioUnitUninitialize(unit)
        if status != noErr {
            logger.warning("🎙️ Warning: AudioUnitUninitialize returned \(status, privacy: .public)")
        }
        isAudioUnitInitialized = false

        // Step 3: Set the new device
        var device = newDeviceID
        status = AudioUnitSetProperty(
            unit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &device,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )

        if status != noErr {
            // Try to recover by restarting with old device
            logger.error("Failed to set new device: \(status, privacy: .public). Attempting recovery...")
            var recoveryDevice = oldDeviceID
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &recoveryDevice,
                UInt32(MemoryLayout<AudioDeviceID>.size))
            let initializeStatus = AudioUnitInitialize(unit)
            isAudioUnitInitialized = initializeStatus == noErr
            if initializeStatus == noErr {
                let startStatus = AudioOutputUnitStart(unit)
                if startStatus == noErr {
                    captureActive.store(true, ordering: .releasing)
                }
            }
            throw CoreAudioRecorderError.failedToSetDevice(status: status)
        }

        // Step 4: Get new device format
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var newDeviceFormat = AudioStreamBasicDescription()
        status = AudioUnitGetProperty(
            unit,
            kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Input,
            1,
            &newDeviceFormat,
            &formatSize
        )

        if status != noErr {
            throw CoreAudioRecorderError.failedToGetDeviceFormat(status: status)
        }

        // Step 5: Configure the callback and apply this device's input selection.
        let newCaptureChannelCount = try configureCaptureFormat(
            deviceID: newDeviceID,
            deviceFormat: newDeviceFormat,
            selectedInputChannels: selectedInputChannels
        )

        try withAudioProcessingQueue {
            do {
                try audioWriter?.changeFormat(
                    sampleRate: newDeviceFormat.mSampleRate, channelCount: newCaptureChannelCount
                )
            } catch {
                recordProcessingFailure(error)
                throw error
            }
        }

        // Step 6: Reallocate buffers if needed
        allocateAudioBuffers(
            maxFrames: renderFrameCapacity(for: newDeviceID),
            channelCount: newCaptureChannelCount,
            resetQueuedAudio: true
        )

        // Update stored format
        deviceFormat = newDeviceFormat
        captureChannelCount = newCaptureChannelCount
        currentDeviceID = newDeviceID

        // Step 7: Reinitialize and restart
        status = AudioUnitInitialize(unit)
        if status != noErr {
            throw CoreAudioRecorderError.failedToInitialize(status: status)
        }
        isAudioUnitInitialized = true

        status = AudioOutputUnitStart(unit)
        if status != noErr {
            throw CoreAudioRecorderError.failedToStart(status: status)
        }
        captureActive.store(true, ordering: .releasing)

        logger.notice("🎙️ Successfully switched to device \(newDeviceID, privacy: .public)")
    }

    // MARK: - AudioUnit Setup

    private func createAudioUnit() throws {
        var desc = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )

        guard let component = AudioComponentFindNext(nil, &desc) else {
            logger.error("AudioUnit not found - HAL Output component unavailable")
            throw CoreAudioRecorderError.audioUnitNotFound
        }

        var unit: AudioUnit?
        var status = AudioComponentInstanceNew(component, &unit)
        guard status == noErr, let audioUnit = unit else {
            logger.error("Failed to create AudioUnit instance: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToCreateAudioUnit(status: status)
        }

        self.audioUnit = audioUnit

        // Enable input on element 1 (input scope)
        var enableInput: UInt32 = 1
        status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_EnableIO,
            kAudioUnitScope_Input,
            1,  // Element 1 = input
            &enableInput,
            UInt32(MemoryLayout<UInt32>.size)
        )

        if status != noErr {
            logger.error("Failed to enable audio input: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToEnableInput(status: status)
        }

        // Disable output on element 0 (output scope)
        var disableOutput: UInt32 = 0
        status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_EnableIO,
            kAudioUnitScope_Output,
            0,  // Element 0 = output
            &disableOutput,
            UInt32(MemoryLayout<UInt32>.size)
        )

        if status != noErr {
            logger.error("Failed to disable audio output: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToDisableOutput(status: status)
        }
    }

    private func setInputDevice(_ deviceID: AudioDeviceID) throws {
        guard let audioUnit = audioUnit else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        var device = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &device,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )

        if status != noErr {
            logger.error("Failed to set input device \(deviceID, privacy: .public): \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToSetDevice(status: status)
        }
    }

    private func configureFormats(selectedInputChannels: [UInt32]?) throws {
        guard let audioUnit = audioUnit else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        // Get the device's native format (input scope, element 1)
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioUnitGetProperty(
            audioUnit,
            kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Input,
            1,
            &deviceFormat,
            &formatSize
        )

        if status != noErr {
            logger.error("Failed to get device format: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToGetDeviceFormat(status: status)
        }

        // Configure output format: 16kHz, mono, PCM Int16
        outputFormat = AudioStreamBasicDescription(
            mSampleRate: 16000.0,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )

        captureChannelCount = try configureCaptureFormat(
            deviceID: currentDeviceID,
            deviceFormat: deviceFormat,
            selectedInputChannels: selectedInputChannels
        )

        // Log format details
        let devSampleRate = deviceFormat.mSampleRate
        let devChannels = deviceFormat.mChannelsPerFrame
        let devBits = deviceFormat.mBitsPerChannel
        let outSampleRate = outputFormat.mSampleRate
        let outChannels = outputFormat.mChannelsPerFrame
        let outBits = outputFormat.mBitsPerChannel
        logger.notice(
            "🎙️ Device format: sampleRate=\(devSampleRate, privacy: .public), channels=\(devChannels, privacy: .public), bitsPerChannel=\(devBits, privacy: .public)"
        )
        logger.notice(
            "🎙️ Output format: sampleRate=\(outSampleRate, privacy: .public), channels=\(outChannels, privacy: .public), bitsPerChannel=\(outBits, privacy: .public)"
        )
        if devSampleRate != outSampleRate {
            logger.notice(
                "🎙️ Converting: \(Int(devSampleRate), privacy: .public)Hz → \(Int(outSampleRate), privacy: .public)Hz")
        }

        freeBuffers()

        allocateAudioBuffers(
            maxFrames: renderFrameCapacity(for: currentDeviceID),
            channelCount: captureChannelCount,
            resetQueuedAudio: true
        )
    }

    private func configureCaptureFormat(
        deviceID: AudioDeviceID,
        deviceFormat: AudioStreamBasicDescription,
        selectedInputChannels: [UInt32]?
    ) throws -> UInt32 {
        guard let audioUnit else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        let selection = AudioInputChannelSelection.resolve(
            deviceChannelCount: deviceFormat.mChannelsPerFrame,
            preferredStereoChannels: getPreferredInputChannels(deviceID: deviceID),
            selectedChannels: selectedInputChannels
        )
        let channelCount = UInt32(selection.deviceChannelIndices.count)
        guard channelCount > 0 else {
            throw CoreAudioRecorderError.failedToSetFormat(status: kAudio_ParamError)
        }

        var callbackFormat = AudioStreamBasicDescription(
            mSampleRate: deviceFormat.mSampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(MemoryLayout<Float32>.size) * channelCount,
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(MemoryLayout<Float32>.size) * channelCount,
            mChannelsPerFrame: channelCount,
            mBitsPerChannel: 32,
            mReserved: 0
        )

        var status = AudioUnitSetProperty(
            audioUnit,
            kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Output,
            1,
            &callbackFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        )
        guard status == noErr else {
            logger.error("Failed to set audio format: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToSetFormat(status: status)
        }

        var channelMap = selection.deviceChannelIndices
        status = channelMap.withUnsafeMutableBytes { bytes in
            AudioUnitSetProperty(
                audioUnit,
                kAudioOutputUnitProperty_ChannelMap,
                kAudioUnitScope_Output,
                1,
                bytes.baseAddress,
                UInt32(bytes.count)
            )
        }
        guard status == noErr else {
            logger.error("Failed to map audio input channels: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToSetFormat(status: status)
        }

        captureChannelSelection = selection
        let mappedChannels = selection.deviceChannelIndices.map { $0 + 1 }
        logger.notice("🎙️ Capturing device input channels: \(mappedChannels, privacy: .public)")
        return channelCount
    }

    private func allocateAudioBuffers(
        maxFrames: UInt32,
        channelCount: UInt32,
        resetQueuedAudio: Bool
    ) {
        let bufferSamples = maxFrames * channelCount

        if bufferSamples > renderBufferSize {
            renderBuffer?.deallocate()
            renderBuffer = UnsafeMutablePointer<Float32>.allocate(capacity: Int(bufferSamples))
            renderBufferSize = bufferSamples
        }

        if inputBufferCapacitySamples != bufferSamples || inputBufferSlots.count != inputRingSlotCount {
            inputBufferSlots.removeAll()
            inputBufferSlots = (0..<inputRingSlotCount).map { _ in
                InputBufferSlot(capacitySamples: bufferSamples)
            }
            inputBufferCapacitySamples = bufferSamples
        }

        if resetQueuedAudio {
            resetAudioProcessingState()
        }
    }

    private func setupInputCallback() throws {
        guard let audioUnit = audioUnit else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        var callbackStruct = AURenderCallbackStruct(
            inputProc: inputCallback,
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )

        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_SetInputCallback,
            kAudioUnitScope_Global,
            0,
            &callbackStruct,
            UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        )

        if status != noErr {
            logger.error("Failed to set input callback: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToSetCallback(status: status)
        }
    }

    private func initializeAudioUnit() throws {
        guard let audioUnit = audioUnit else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        guard !isAudioUnitInitialized else { return }

        let status = AudioUnitInitialize(audioUnit)
        if status != noErr {
            logger.error("Failed to initialize AudioUnit: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToInitialize(status: status)
        }
        isAudioUnitInitialized = true
    }

    private func startAudioUnit() throws {
        guard let audioUnit = audioUnit, isAudioUnitInitialized else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }

        captureActive.store(true, ordering: .releasing)
        let status = AudioOutputUnitStart(audioUnit)
        if status != noErr {
            captureActive.store(false, ordering: .releasing)
            logger.error("Failed to start AudioUnit: \(status, privacy: .public)")
            throw CoreAudioRecorderError.failedToStart(status: status)
        }
        isCaptureRunning = true
    }

    private func stopRunningAudioUnit(_ unit: AudioUnit) {
        captureActive.store(false, ordering: .releasing)
        let stopStatus = AudioOutputUnitStop(unit)
        if stopStatus != noErr {
            logger.warning("🎙️ AudioOutputUnitStop returned \(stopStatus, privacy: .public)")
        }
        isCaptureRunning = false

        waitForRenderCallbacksToFinish()

        let resetStatus = AudioUnitReset(unit, kAudioUnitScope_Global, 0)
        if resetStatus != noErr {
            logger.warning("🎙️ AudioUnitReset returned \(resetStatus, privacy: .public)")
        }
    }

    private func isPrepared(for deviceID: AudioDeviceID, selectedInputChannels: [UInt32]?) -> Bool {
        guard let audioUnit, isAudioUnitInitialized,
              currentDeviceID == deviceID, isDeviceAvailable(deviceID) else { return false }

        // A DAW or a Bluetooth route change can reconfigure an existing device
        // without changing its ID. The cached AUHAL client format then becomes
        // stale: starting still succeeds, but rendering can produce no audio.
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var sampleRate: Double = 0
        var size = UInt32(MemoryLayout<Double>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &sampleRate) == noErr,
              sampleRate == deviceFormat.mSampleRate else { return false }

        var currentFormat = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioUnitGetProperty(
            audioUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1,
            &currentFormat, &size
        ) == noErr else { return false }

        return currentFormat.mSampleRate == deviceFormat.mSampleRate
            && currentFormat.mChannelsPerFrame == deviceFormat.mChannelsPerFrame
            && renderFrameCapacity(for: deviceID) <= renderBufferSize / captureChannelCount
            && captureChannelSelection == AudioInputChannelSelection.resolve(
                deviceChannelCount: currentFormat.mChannelsPerFrame,
                preferredStereoChannels: getPreferredInputChannels(deviceID: deviceID),
                selectedChannels: selectedInputChannels
            )
    }

    private func validateDevice(_ deviceID: AudioDeviceID) throws {
        if deviceID == 0 {
            logger.error("Cannot start recording - no valid audio device (deviceID is 0)")
            throw CoreAudioRecorderError.failedToSetDevice(status: 0)
        }

        guard isDeviceAvailable(deviceID) else {
            logger.error("Cannot start recording - device \(deviceID, privacy: .public) is no longer available")
            throw CoreAudioRecorderError.deviceNotAvailable
        }
    }

    /// Returns the written duration, including the converter tail.
    @discardableResult
    private func closeOutputFile() -> TimeInterval? {
        withAudioProcessingQueue {
            guard let writer = audioWriter else { return nil }
            do {
                try writer.finish()
            } catch {
                recordProcessingFailure(error)
            }
            audioWriter = nil
            return writer.writtenDuration
        }
    }

    private func teardownPreparedAudioUnit() {
        idleCaptureActive.store(false, ordering: .releasing)
        firstAudioTimestamp.disarm()
        captureActive.store(false, ordering: .releasing)
        if let unit = audioUnit {
            AudioOutputUnitStop(unit)
            waitForRenderCallbacksToFinish()
            if isAudioUnitInitialized {
                AudioUnitUninitialize(unit)
            }
            AudioComponentInstanceDispose(unit)
            audioUnit = nil
        }
        isCaptureRunning = false
        drainAudioProcessingQueue()
        logDroppedInputBufferCounters(context: "teardown")
        isAudioUnitInitialized = false
        withAudioProcessingQueue { preRoll = nil }
        pendingPreRollPress.store(0, ordering: .relaxed)
        freeBuffers()
    }

    private func freeBuffers() {
        drainAudioProcessingQueue()

        if let buffer = renderBuffer {
            buffer.deallocate()
            renderBuffer = nil
            renderBufferSize = 0
        }

        inputBufferSlots.removeAll()
        inputBufferCapacitySamples = 0
        resetAudioProcessingState()
    }

    private func resetMeters() {
        averagePowerBits.store(Float32(-160.0).bitPattern, ordering: .relaxed)
        peakPowerBits.store(Float32(-160.0).bitPattern, ordering: .relaxed)
    }

    // MARK: - Input Callback

    private let inputCallback: AURenderCallback = {
        (
            inRefCon,
            ioActionFlags,
            inTimeStamp,
            inBusNumber,
            inNumberFrames,
            ioData
        ) -> OSStatus in

        let recorder = Unmanaged<CoreAudioRecorder>.fromOpaque(inRefCon).takeUnretainedValue()
        return recorder.handleInputBuffer(
            ioActionFlags: ioActionFlags,
            inTimeStamp: inTimeStamp,
            inBusNumber: inBusNumber,
            inNumberFrames: inNumberFrames
        )
    }

    private func handleInputBuffer(
        ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        inTimeStamp: UnsafePointer<AudioTimeStamp>,
        inBusNumber: UInt32,
        inNumberFrames: UInt32
    ) -> OSStatus {

        renderCallbacksInFlight.wrappingIncrement(ordering: .acquiringAndReleasing)
        defer {
            renderCallbacksInFlight.wrappingDecrement(ordering: .acquiringAndReleasing)
        }

        guard let audioUnit = audioUnit,
            captureActive.load(ordering: .acquiring)
        else {
            return noErr
        }

        let channelCount = captureChannelCount
        let inputSampleRate = deviceFormat.mSampleRate
        let requiredSamples = inNumberFrames * channelCount

        guard let renderBuf = renderBuffer,
            requiredSamples <= renderBufferSize,
            requiredSamples <= inputBufferCapacitySamples
        else {
            droppedInputBuffersCapacity.wrappingIncrement(ordering: .relaxed)
            return noErr
        }

        let bytesPerFrame = UInt32(MemoryLayout<Float32>.size) * channelCount
        let bufferSize = inNumberFrames * bytesPerFrame

        var bufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(
                mNumberChannels: channelCount,
                mDataByteSize: bufferSize,
                mData: renderBuf
            )
        )

        // Render audio from the input
        let status = AudioUnitRender(
            audioUnit,
            ioActionFlags,
            inTimeStamp,
            inBusNumber,
            inNumberFrames,
            &bufferList
        )

        if status != noErr {
            return status
        }

        let capturedAt = DispatchTime.now().uptimeNanoseconds
        if inNumberFrames > 0 { firstAudioTimestamp.capture(at: capturedAt) }

        let capturedEnd = capturedEndNanoseconds(
            timeStamp: inTimeStamp.pointee, frameCount: inNumberFrames, sampleRate: inputSampleRate
        )
        capturedThroughTimestamp.store(capturedEnd, ordering: .releasing)

        // Calculate audio meters from input buffer
        calculateMeters(from: &bufferList, frameCount: inNumberFrames)

        enqueueInputBuffer(
            &bufferList,
            frameCount: inNumberFrames,
            inputSampleRate: inputSampleRate,
            capturedAt: capturedEnd
        )

        return noErr
    }

    /// Host time of the buffer's last captured sample, in the DispatchTime uptime clock.
    /// Clamped to delivery time so an unexpected timestamp can only lengthen a release tail.
    private func capturedEndNanoseconds(timeStamp: AudioTimeStamp, frameCount: UInt32, sampleRate: Double) -> UInt64 {
        let deliveredAt = DispatchTime.now().uptimeNanoseconds
        guard timeStamp.mFlags.contains(.hostTimeValid), timeStamp.mHostTime > 0, sampleRate > 0,
            hostTimeBase.denom > 0
        else { return deliveredAt }
        let start = timeStamp.mHostTime.multipliedReportingOverflow(by: UInt64(hostTimeBase.numer))
        guard !start.overflow else { return deliveredAt }
        let end = start.partialValue / UInt64(hostTimeBase.denom)
            + UInt64(Double(frameCount) * 1_000_000_000 / sampleRate)
        return min(end, deliveredAt)
    }

    private func calculateMeters(from bufferList: inout AudioBufferList, frameCount: UInt32) {
        guard let data = bufferList.mBuffers.mData else { return }
        guard frameCount > 0 else { return }

        let samples = data.assumingMemoryBound(to: Float32.self)
        let channelCount = Int(bufferList.mBuffers.mNumberChannels)
        let totalSamples = Int(frameCount) * channelCount

        guard totalSamples > 0 else { return }

        var sum: Float = 0.0
        var peak: Float = 0.0

        for i in 0..<totalSamples {
            let sample = abs(samples[i])
            sum += sample * sample
            if sample > peak {
                peak = sample
            }
        }

        let rms = sqrt(sum / Float(totalSamples))
        let avgDb = 20.0 * log10(max(rms, 0.000001))
        let peakDb = 20.0 * log10(max(peak, 0.000001))

        averagePowerBits.store(avgDb.bitPattern, ordering: .relaxed)
        peakPowerBits.store(peakDb.bitPattern, ordering: .relaxed)
    }

    private func enqueueInputBuffer(
        _ inputBuffer: inout AudioBufferList,
        frameCount: UInt32,
        inputSampleRate: Double,
        capturedAt: UInt64
    ) {
        guard !inputBufferSlots.isEmpty,
            let inputData = inputBuffer.mBuffers.mData
        else {
            return
        }

        let channelCount = inputBuffer.mBuffers.mNumberChannels
        let sampleCount = frameCount * channelCount

        guard sampleCount <= inputBufferCapacitySamples else {
            droppedInputBuffersCapacity.wrappingIncrement(ordering: .relaxed)
            return
        }

        let writeIndex = inputWriteIndex.load(ordering: .relaxed)
        let readIndex = inputReadIndex.load(ordering: .acquiring)
        guard writeIndex - readIndex < UInt64(inputBufferSlots.count) else {
            droppedInputBuffersBackpressure.wrappingIncrement(ordering: .relaxed)
            return
        }

        let slot = inputBufferSlots[Int(writeIndex % UInt64(inputBufferSlots.count))]
        slot.frameCount = frameCount
        slot.channelCount = channelCount
        slot.sampleRate = inputSampleRate
        slot.endNanoseconds = capturedAt

        let inputSamples = inputData.assumingMemoryBound(to: Float32.self)
        slot.samples.update(from: inputSamples, count: Int(sampleCount))

        inputWriteIndex.store(writeIndex + 1, ordering: .releasing)
        scheduleAudioProcessing()
    }

    private func scheduleAudioProcessing() {
        let wasScheduled = audioProcessingScheduled.exchange(true, ordering: .acquiringAndReleasing)
        guard !wasScheduled else { return }

        audioProcessingQueue.async { [weak self] in
            self?.processQueuedInputBuffers()
        }
    }

    private func processQueuedInputBuffers(maxBuffers: Int? = nil) {
        var processedBuffers = 0

        while maxBuffers.map({ processedBuffers < $0 }) ?? true {
            let readIndex = inputReadIndex.load(ordering: .relaxed)
            let writeIndex = inputWriteIndex.load(ordering: .acquiring)

            guard readIndex < writeIndex, !inputBufferSlots.isEmpty else {
                audioProcessingScheduled.store(false, ordering: .releasing)

                let latestReadIndex = inputReadIndex.load(ordering: .acquiring)
                let latestWriteIndex = inputWriteIndex.load(ordering: .acquiring)
                if latestReadIndex < latestWriteIndex {
                    scheduleAudioProcessing()
                }
                return
            }

            let slot = inputBufferSlots[Int(readIndex % UInt64(inputBufferSlots.count))]
            convertAndWriteToFile(
                inputSamples: slot.samples,
                frameCount: slot.frameCount,
                inputChannels: slot.channelCount,
                inputSampleRate: slot.sampleRate,
                endNanoseconds: slot.endNanoseconds
            )
            slot.samples.update(repeating: 0, count: Int(slot.capacitySamples))
            inputReadIndex.store(readIndex + 1, ordering: .releasing)
            processedBuffers += 1
        }

        if maxBuffers != nil,
            inputReadIndex.load(ordering: .acquiring) < inputWriteIndex.load(ordering: .acquiring)
        {
            scheduleAudioProcessing()
        }
    }

    private func drainAudioProcessingQueue() {
        withAudioProcessingQueue {
            processQueuedInputBuffers()
        }
    }

    private func withAudioProcessingQueue<T>(_ body: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: audioProcessingQueueKey) != nil {
            return try body()
        }
        return try audioProcessingQueue.sync(execute: body)
    }

    private func waitForRenderCallbacksToFinish() {
        while renderCallbacksInFlight.load(ordering: .acquiring) > 0 {
            Thread.sleep(forTimeInterval: 0.001)
        }
    }

    private func logDroppedInputBufferCounters(context: String) {
        let backpressureDrops = droppedInputBuffersBackpressure.exchange(0, ordering: .acquiringAndReleasing)
        let capacityDrops = droppedInputBuffersCapacity.exchange(0, ordering: .acquiringAndReleasing)

        if backpressureDrops > 0 || capacityDrops > 0 {
            logger.warning(
                "🎙️ Dropped input buffers context=\(context, privacy: .public) backpressure=\(backpressureDrops, privacy: .public) capacity=\(capacityDrops, privacy: .public)"
            )
        }
    }

    private func resetAudioProcessingState() {
        inputWriteIndex.store(0, ordering: .relaxed)
        inputReadIndex.store(0, ordering: .relaxed)
        audioProcessingScheduled.store(false, ordering: .relaxed)
    }

    private func convertAndWriteToFile(
        inputSamples: UnsafeMutablePointer<Float32>,
        frameCount: UInt32,
        inputChannels: UInt32,
        inputSampleRate: Double,
        endNanoseconds: UInt64
    ) {
        let samples = UnsafeBufferPointer(start: inputSamples, count: Int(frameCount) * Int(inputChannels))
        guard let audioWriter else {
            appendToPreRoll(
                samples, inputChannels: inputChannels, inputSampleRate: inputSampleRate,
                endNanoseconds: endNanoseconds
            )
            return
        }
        guard processingFailure == nil else { return }
        do {
            try audioWriter.append(
                samples, frameCount: frameCount, sampleRate: inputSampleRate, channelCount: inputChannels
            )
            onCaptureProgress?(audioWriter.writtenFrames, endNanoseconds)
        } catch {
            recordProcessingFailure(error)
        }
    }

    private func appendToPreRoll(
        _ samples: UnsafeBufferPointer<Float32>, inputChannels: UInt32, inputSampleRate: Double,
        endNanoseconds: UInt64
    ) {
        guard var buffer = preRoll else { return }
        if buffer.sampleRate != inputSampleRate || buffer.channelCount != Int(inputChannels) {
            buffer = PreRollBuffer(sampleRate: inputSampleRate, channelCount: Int(inputChannels))
        }
        // Release the stored copy so appending mutates the buffer in place.
        preRoll = nil
        let press = pendingPreRollPress.load(ordering: .relaxed)
        buffer.append(samples, endNanoseconds: endNanoseconds, pendingPressNanoseconds: press == 0 ? nil : press)
        preRoll = buffer
    }

    private func attachPreRoll(to writer: RecordingAudioWriter, pressNanoseconds: UInt64?) throws -> TimeInterval {
        guard var buffer = preRoll else { return 0 }
        preRoll = nil
        guard let pressNanoseconds else { return 0 }
        let duration = try writer.appendPreRoll(from: &buffer, pressNanoseconds: pressNanoseconds)
        preRollStartNanoseconds = writer.preRollStartNanoseconds
        return duration
    }

    private func recordProcessingFailure(_ error: Error) {
        guard processingFailure == nil else { return }
        processingFailure = error
        logger.error("Recording audio processing failed: \(error, privacy: .public)")
    }

    private func renderFrameCapacity(for deviceID: AudioDeviceID) -> UInt32 {
        max(maxFramesPerRender, getBufferFrameSize(deviceID: deviceID) ?? maxFramesPerRender)
    }

    // MARK: - Device Info Logging

    private func logDeviceDetails(deviceID: AudioDeviceID) {
        // Get device name
        let deviceName =
            getDeviceStringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceNameCFString) ?? "Unknown"

        // Get device UID
        let deviceUID =
            getDeviceStringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID) ?? "Unknown"

        // Get transport type
        let transportType = getTransportType(deviceID: deviceID)

        // Get manufacturer
        let manufacturer =
            getDeviceStringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceManufacturerCFString)
            ?? "Unknown"

        logger.notice("🎙️ Device info: name=\(deviceName, privacy: .public), uid=\(deviceUID, privacy: .public)")
        logger.notice(
            "🎙️ Device details: transport=\(transportType, privacy: .public), manufacturer=\(manufacturer, privacy: .public)"
        )

        // Get buffer frame size
        if let bufferSize = getBufferFrameSize(deviceID: deviceID) {
            let latencyMs = (Double(bufferSize) / 48000.0) * 1000.0  // Approximate latency assuming 48kHz
            logger.notice(
                "🎙️ Buffer size: \(bufferSize, privacy: .public) frames, ~latency: \(String(format: "%.1f", latencyMs), privacy: .public)ms"
            )
        }
    }

    private func getDeviceStringProperty(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var propertySize = UInt32(MemoryLayout<CFString>.size)
        var property = "" as CFString

        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &propertySize,
            &property
        )

        if status == noErr {
            return property as String
        }
        return nil
    }

    private func getTransportType(deviceID: AudioDeviceID) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var transportType: UInt32 = 0
        var propertySize = UInt32(MemoryLayout<UInt32>.size)

        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &propertySize,
            &transportType
        )

        if status != noErr {
            return "Unknown"
        }

        switch transportType {
        case kAudioDeviceTransportTypeBuiltIn:
            return "Built-in"
        case kAudioDeviceTransportTypeUSB:
            return "USB"
        case kAudioDeviceTransportTypeBluetooth:
            return "Bluetooth"
        case kAudioDeviceTransportTypeBluetoothLE:
            return "Bluetooth LE"
        case kAudioDeviceTransportTypeAggregate:
            return "Aggregate"
        case kAudioDeviceTransportTypeVirtual:
            return "Virtual"
        case kAudioDeviceTransportTypePCI:
            return "PCI"
        case kAudioDeviceTransportTypeFireWire:
            return "FireWire"
        case kAudioDeviceTransportTypeDisplayPort:
            return "DisplayPort"
        case kAudioDeviceTransportTypeHDMI:
            return "HDMI"
        case kAudioDeviceTransportTypeAVB:
            return "AVB"
        case kAudioDeviceTransportTypeThunderbolt:
            return "Thunderbolt"
        default:
            return "Other (\(transportType))"
        }
    }

    private func getBufferFrameSize(deviceID: AudioDeviceID) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var bufferSize: UInt32 = 0
        var propertySize = UInt32(MemoryLayout<UInt32>.size)

        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &propertySize,
            &bufferSize
        )

        return status == noErr ? bufferSize : nil
    }

    private func getPreferredInputChannels(deviceID: AudioDeviceID) -> [UInt32]? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }

        var channels = [UInt32](repeating: 0, count: 2)
        var propertySize = UInt32(MemoryLayout<UInt32>.size * channels.count)
        let status = channels.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                &propertySize,
                bytes.baseAddress!
            )
        }

        return status == noErr ? channels : nil
    }

    /// Checks if a device is currently available using Apple's kAudioDevicePropertyDeviceIsAlive
    private func isDeviceAvailable(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsAlive,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var isAlive: UInt32 = 0
        var propertySize = UInt32(MemoryLayout<UInt32>.size)

        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &propertySize,
            &isAlive
        )

        return status == noErr && isAlive == 1
    }
}

// MARK: - Error Types

enum CoreAudioRecorderError: LocalizedError {
    case audioUnitNotFound
    case audioUnitNotInitialized
    case deviceNotAvailable
    case failedToCreateAudioUnit(status: OSStatus)
    case failedToEnableInput(status: OSStatus)
    case failedToDisableOutput(status: OSStatus)
    case failedToSetDevice(status: OSStatus)
    case failedToGetDeviceFormat(status: OSStatus)
    case failedToSetFormat(status: OSStatus)
    case failedToSetCallback(status: OSStatus)
    case failedToInitialize(status: OSStatus)
    case failedToStart(status: OSStatus)

    var status: OSStatus? {
        switch self {
        case .audioUnitNotFound, .audioUnitNotInitialized, .deviceNotAvailable:
            return nil
        case .failedToCreateAudioUnit(let status), .failedToEnableInput(let status),
            .failedToDisableOutput(let status), .failedToSetDevice(let status),
            .failedToGetDeviceFormat(let status), .failedToSetFormat(let status),
            .failedToSetCallback(let status), .failedToInitialize(let status),
            .failedToStart(let status):
            return status
        }
    }

    /// True when coreaudiod has stopped answering and macOS audio needs a restart.
    static func isAudioSystemNotRunning(_ error: Error) -> Bool {
        (error as? CoreAudioRecorderError)?.status == kAudioHardwareNotRunningError
    }

    var errorDescription: String? {
        switch self {
        case .audioUnitNotFound:
            return String(localized: "HAL Output AudioUnit not found")
        case .audioUnitNotInitialized:
            return String(localized: "AudioUnit not initialized")
        case .deviceNotAvailable:
            return String(localized: "Audio device is no longer available")
        case .failedToCreateAudioUnit(let status):
            return String(format: String(localized: "Failed to create AudioUnit: %lld"), Int64(status))
        case .failedToEnableInput(let status):
            return String(format: String(localized: "Failed to enable input: %lld"), Int64(status))
        case .failedToDisableOutput(let status):
            return String(format: String(localized: "Failed to disable output: %lld"), Int64(status))
        case .failedToSetDevice(let status):
            return String(format: String(localized: "Failed to set input device: %lld"), Int64(status))
        case .failedToGetDeviceFormat(let status):
            return String(format: String(localized: "Failed to get device format: %lld"), Int64(status))
        case .failedToSetFormat(let status):
            return String(format: String(localized: "Failed to set audio format: %lld"), Int64(status))
        case .failedToSetCallback(let status):
            return String(format: String(localized: "Failed to set input callback: %lld"), Int64(status))
        case .failedToInitialize(let status):
            return String(format: String(localized: "Failed to initialize AudioUnit: %lld"), Int64(status))
        case .failedToStart(let status):
            return String(format: String(localized: "Failed to start AudioUnit: %lld"), Int64(status))
        }
    }
}

import AVFoundation

/// Turns the microphone's buffers into 16-bit mono at the recording's sample rate, as one continuous stream.
///
/// The converter removes what the lower rate cannot carry, which would otherwise come back as noise among the
/// speech, and it keeps its place between buffers, so nothing is lost where one ends and the next begins.
/// Use it from one queue at a time.
final class MicrophoneResampler {
    enum ResamplerError: Error {
        case unsupportedFormat
        case outOfMemory
    }

    let inputSampleRate: Double
    private let inputFormat: AVAudioFormat
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private var input: AVAudioPCMBuffer?

    init(inputSampleRate: Double, outputSampleRate: Double) throws {
        guard inputSampleRate > 0, outputSampleRate > 0,
            let inputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: inputSampleRate, channels: 1, interleaved: false),
            let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: outputSampleRate, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else { throw ResamplerError.unsupportedFormat }
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: 4096) else {
            throw ResamplerError.outOfMemory
        }
        // The default algorithm lets sound above the limit through at 96 and 192 kHz, whatever its quality.
        converter.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        self.inputSampleRate = inputSampleRate
        self.inputFormat = inputFormat
        self.converter = converter
        self.output = output
    }

    /// Mixes interleaved channels to mono and returns the samples that are ready. The last few hundredths of
    /// a second stay inside until the next call or `finish()`.
    func convert(_ samples: UnsafePointer<Float32>, frameCount: Int, channelCount: Int) throws -> Data {
        guard frameCount > 0, channelCount > 0 else { return Data() }
        let buffer = try inputBuffer(frameCount: frameCount)
        guard let mono = buffer.floatChannelData?[0] else { throw ResamplerError.outOfMemory }

        for frame in 0..<frameCount {
            var sum: Float32 = 0
            for channel in 0..<channelCount { sum += samples[frame * channelCount + channel] }
            mono[frame] = sum / Float32(channelCount)
        }
        return try drain(buffer, then: .noDataNow)
    }

    /// Returns the samples still held inside. The stream ends here.
    func finish() throws -> Data {
        try drain(nil, then: .endOfStream)
    }

    private func inputBuffer(frameCount: Int) throws -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(frameCount)
        if input == nil || input!.frameCapacity < frames {
            input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frames)
        }
        guard let input else { throw ResamplerError.outOfMemory }
        input.frameLength = frames
        return input
    }

    private func drain(_ buffer: AVAudioPCMBuffer?, then ending: AVAudioConverterInputStatus) throws -> Data {
        // The converter calls the block before `convert` returns, on this thread.
        nonisolated(unsafe) var pending = buffer
        var result = Data()
        while true {
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
                defer { pending = nil }
                inputStatus.pointee = pending == nil ? ending : .haveData
                return pending
            }
            if status == .error { throw conversionError ?? ResamplerError.unsupportedFormat }
            if let samples = output.int16ChannelData?[0], output.frameLength > 0 {
                result.append(UnsafeBufferPointer(start: samples, count: Int(output.frameLength)))
            }
            if status != .haveData { return result }
        }
    }
}

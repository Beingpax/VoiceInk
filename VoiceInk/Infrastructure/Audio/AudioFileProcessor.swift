import AVFoundation
import Foundation
import os

class AudioProcessor {
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "AudioProcessor")

    struct AudioFormat {
        static let targetSampleRate: Double = 16000.0
        static let targetChannels: UInt32 = 1
        static let targetBitDepth: UInt32 = 16
    }

    enum AudioProcessingError: LocalizedError {
        case invalidAudioFile
        case conversionFailed
        case exportFailed
        case unsupportedFormat
        case sampleExtractionFailed

        var errorDescription: String? {
            switch self {
            case .invalidAudioFile:
                return String(localized: "The audio file is invalid or corrupted")
            case .conversionFailed:
                return String(localized: "Failed to convert the audio format")
            case .exportFailed:
                return String(localized: "Failed to export the processed audio")
            case .unsupportedFormat:
                return String(localized: "The audio format is not supported")
            case .sampleExtractionFailed:
                return String(localized: "Failed to extract audio samples")
            }
        }
    }

    func processAudioToSamples(_ url: URL) async throws -> [Float] {
        do {
            return try readUsingAudioFile(url)
        } catch {
            // AVAudioFile can choke on some container/codec combinations that
            // the media stack can otherwise play (e.g. avfaudio error -50 on
            // certain mp4/m4a meeting recordings, issue #799). AVAssetReader
            // is a more resilient fallback for media containers and delivers
            // target LPCM directly, avoiding manual seeking and conversion.
            logger.warning(
                "AVAudioFile pipeline failed for \(url.lastPathComponent, privacy: .public): \(error, privacy: .public). Falling back to AVAssetReader."
            )
            return try await readUsingAssetReader(url)
        }
    }

    // Decode in chunks to keep peak memory low.
    private static let readChunkFrames: AVAudioFrameCount = 1 << 19

    private func readUsingAudioFile(_ url: URL) throws -> [Float] {
        guard let audioFile = try? AVAudioFile(forReading: url) else {
            throw AudioProcessingError.invalidAudioFile
        }

        let format = audioFile.processingFormat
        let totalFrames = audioFile.length

        guard
            let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: AudioFormat.targetSampleRate,
                channels: AudioFormat.targetChannels,
                interleaved: false
            )
        else {
            throw AudioProcessingError.unsupportedFormat
        }

        guard totalFrames > 0 else { return [] }

        let ratio = AudioFormat.targetSampleRate / format.sampleRate
        let chunkFrames = AVAudioFrameCount(min(Int64(Self.readChunkFrames), totalFrames))
        guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else {
            throw AudioProcessingError.conversionFailed
        }

        var allSamples: [Float] = []
        // The header length is untrusted, so reserve at most one hour up front.
        let estimatedSamples = (Double(totalFrames) * ratio).rounded(.up) + 1024
        allSamples.reserveCapacity(Int(min(estimatedSamples, AudioFormat.targetSampleRate * 3600)))

        func readNextChunk() throws -> Bool {
            let remainingFrames = totalFrames - audioFile.framePosition
            guard remainingFrames > 0 else { return false }
            try audioFile.read(into: inputBuffer, frameCount: min(chunkFrames, AVAudioFrameCount(remainingFrames)))
            return inputBuffer.frameLength > 0
        }

        if format.sampleRate == AudioFormat.targetSampleRate && format.channelCount == AudioFormat.targetChannels {
            while try readNextChunk() {
                appendMonoSamples(from: inputBuffer, to: &allSamples)
            }
        } else {
            guard let converter = AVAudioConverter(from: format, to: outputFormat) else {
                throw AudioProcessingError.conversionFailed
            }
            let outputCapacity = AVAudioFrameCount((Double(chunkFrames) * ratio).rounded(.up)) + 1024
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputCapacity) else {
                throw AudioProcessingError.conversionFailed
            }

            var reachedEndOfFile = false
            while !reachedEndOfFile {
                reachedEndOfFile = try !readNextChunk()
                var inputDelivered = false
                var status: AVAudioConverterOutputStatus
                // Drain this chunk before the input buffer is refilled.
                repeat {
                    var conversionError: NSError?
                    status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
                        if reachedEndOfFile {
                            outStatus.pointee = .endOfStream
                            return nil
                        }
                        if inputDelivered {
                            outStatus.pointee = .noDataNow
                            return nil
                        }
                        inputDelivered = true
                        outStatus.pointee = .haveData
                        return inputBuffer
                    }
                    if conversionError != nil || status == .error {
                        throw AudioProcessingError.conversionFailed
                    }
                    appendMonoSamples(from: outputBuffer, to: &allSamples)
                } while status == .haveData
            }
        }

        return allSamples
    }

    private func readUsingAssetReader(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        // Match the legacy behavior of processing one stream by using the
        // primary audio track rather than attempting to mix multiple tracks.
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw AudioProcessingError.invalidAudioFile
        }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: AudioFormat.targetSampleRate,
            AVNumberOfChannelsKey: AudioFormat.targetChannels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false

        guard reader.canAdd(output) else {
            throw AudioProcessingError.conversionFailed
        }
        reader.add(output)

        guard reader.startReading() else {
            throw reader.error ?? AudioProcessingError.sampleExtractionFailed
        }

        var samples: [Float] = []
        do {
            while let sampleBuffer = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                try validateAssetReaderOutputFormat(sampleBuffer)

                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
                let byteCount = CMBlockBufferGetDataLength(blockBuffer)
                guard byteCount >= MemoryLayout<Float>.size else { continue }

                var chunk = [Float](repeating: 0, count: byteCount / MemoryLayout<Float>.size)
                let status = chunk.withUnsafeMutableBytes { destination in
                    CMBlockBufferCopyDataBytes(
                        blockBuffer,
                        atOffset: 0,
                        dataLength: destination.count,
                        destination: destination.baseAddress!
                    )
                }
                guard status == kCMBlockBufferNoErr else {
                    throw AudioProcessingError.sampleExtractionFailed
                }
                samples.append(contentsOf: chunk)
            }
        } catch {
            reader.cancelReading()
            throw error
        }

        if reader.status == .failed {
            throw reader.error ?? AudioProcessingError.sampleExtractionFailed
        }
        if reader.status == .cancelled {
            throw CancellationError()
        }
        guard !samples.isEmpty else {
            throw AudioProcessingError.sampleExtractionFailed
        }

        return samples
    }

    private func validateAssetReaderOutputFormat(_ sampleBuffer: CMSampleBuffer) throws {
        guard
            let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
            let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)
        else {
            throw AudioProcessingError.sampleExtractionFailed
        }

        let format = streamDescription.pointee
        let isFloat = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isBigEndian = (format.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
        let isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        guard
            format.mFormatID == kAudioFormatLinearPCM,
            abs(format.mSampleRate - AudioFormat.targetSampleRate) < 1.0,
            format.mChannelsPerFrame == AudioFormat.targetChannels,
            format.mBitsPerChannel == 32,
            isFloat,
            !isBigEndian,
            // Interleaving only changes the byte layout for multi-channel
            // audio; mono is identical either way, so don't reject it.
            format.mChannelsPerFrame == 1 || !isNonInterleaved
        else {
            throw AudioProcessingError.conversionFailed
        }
    }

    private func appendMonoSamples(from buffer: AVAudioPCMBuffer, to samples: inout [Float]) {
        guard let channelData = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        samples.append(contentsOf: UnsafeBufferPointer(start: channelData[0], count: Int(buffer.frameLength)))
    }

    func saveSamplesAsWav(samples: [Float], to url: URL) throws {
        let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: AudioFormat.targetSampleRate,
            channels: AudioFormat.targetChannels,
            interleaved: true
        )

        guard let outputFormat = outputFormat else {
            throw AudioProcessingError.unsupportedFormat
        }

        let blockFrames = 1 << 16
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: AVAudioFrameCount(min(max(samples.count, 1), blockFrames))
            ),
            let destination = buffer.int16ChannelData?[0]
        else {
            throw AudioProcessingError.conversionFailed
        }

        let audioFile = try AVAudioFile(
            forWriting: url,
            settings: outputFormat.settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )

        try samples.withUnsafeBufferPointer { source in
            var offset = 0
            while offset < source.count {
                let count = min(Int(buffer.frameCapacity), source.count - offset)
                for index in 0..<count {
                    destination[index] = Int16(max(-1.0, min(1.0, source[offset + index])) * Float(Int16.max))
                }
                buffer.frameLength = AVAudioFrameCount(count)
                try audioFile.write(from: buffer)
                offset += count
            }
        }
    }
}

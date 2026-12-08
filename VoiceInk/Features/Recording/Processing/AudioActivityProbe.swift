import AVFoundation
import Foundation

/// Counts frames whose energy rises above the recording's background level.
enum AudioActivityProbe {
    static let retryThresholdSeconds = 0.5
    static let warningThresholdSeconds = 1.5

    private static let frameSeconds = 0.03
    private static let marginOverFloorDB: Float = 15
    private static let absoluteFloorDB: Float = -65

    private enum ProbeError: Error {
        case unsupportedAudioFormat
    }

    static func audibleActivitySeconds(in url: URL) throws -> Double {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frameLength = Int(file.processingFormat.sampleRate * frameSeconds)
        guard frameLength > 0,
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8_192)
        else { throw ProbeError.unsupportedAudioFormat }

        var levels: [Float] = []
        var energy: Float = 0
        var sampleCount = 0
        let fileLength = file.length

        while file.framePosition < fileLength {
            try file.read(into: buffer)
            guard buffer.frameLength > 0 else { break }
            guard let channel = buffer.floatChannelData?[0] else { throw ProbeError.unsupportedAudioFormat }

            for index in 0..<Int(buffer.frameLength) {
                energy += channel[index] * channel[index]
                sampleCount += 1
                if sampleCount == frameLength {
                    levels.append(10 * log10(energy / Float(frameLength) + 1e-12))
                    energy = 0
                    sampleCount = 0
                }
            }
        }

        guard levels.count >= 10 else { return 0 }
        levels.sort()
        let noiseFloor = levels[levels.count / 10]
        let threshold = max(noiseFloor + marginOverFloorDB, absoluteFloorDB)
        let activeFrameCount = levels.count - (levels.firstIndex { $0 > threshold } ?? levels.count)
        return Double(activeFrameCount) * frameSeconds
    }
}

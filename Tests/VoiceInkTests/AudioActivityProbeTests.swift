import AVFoundation
import Foundation
import Testing
@testable import VoiceInk

struct AudioActivityProbeTests {
    @Test(arguments: [
        (amplitude: Float(0.01), expectedSeconds: 0.99),
        (amplitude: Float(0.0001), expectedSeconds: 0.0),
    ])
    func measuresActivityInWAV(amplitude: Float, expectedSeconds: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_640))
        buffer.frameLength = buffer.frameCapacity
        let channel = try #require(buffer.floatChannelData?[0])

        // Use whole 30 ms frames. The burst spans multiple file reads.
        for index in 0..<Int(buffer.frameLength) {
            channel[index] = (4_800..<20_640).contains(index) ? amplitude : 0
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }

        let activity = try AudioActivityProbe.audibleActivitySeconds(in: url)
        #expect(abs(activity - expectedSeconds) < 0.001)
    }
}

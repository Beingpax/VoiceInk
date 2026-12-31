import Foundation
import Testing
@testable import VoiceInk

struct MicrophoneResamplerTests {
    /// Sample rates of real microphones, with the buffer lengths the system delivers.
    static let inputs: [(rate: Double, bufferLength: Int)] = [
        (48000, 512), (48000, 480), (44100, 512), (96000, 512), (192000, 512), (24000, 512), (16000, 512),
        (11025, 512), (8000, 160),
    ]

    @Test(arguments: inputs)
    func theLengthOfTheRecordingIsKept(rate: Double, bufferLength: Int) throws {
        let output = try resample(tone(1000, rate: rate, seconds: 3), rate: rate, bufferLength: bufferLength)
        #expect(abs(output.count - 48000) <= 1)
    }

    @Test(arguments: inputs)
    func aToneComesThroughClean(rate: Double, bufferLength: Int) throws {
        let output = try resample(tone(1000, rate: rate, seconds: 1), rate: rate, bufferLength: bufferLength)
        let (level, distortion) = fit(1000, in: output)
        #expect(abs(level - -6) < 0.1)
        #expect(distortion < -70)
    }

    @Test(arguments: [
        (48000.0, 9000.0), (48000, 10000), (48000, 15000), (44100, 9000), (96000, 9000), (96000, 30000), (192000, 9000),
    ])
    func aToneThatSixteenKilohertzCannotCarryIsRemoved(rate: Double, frequency: Double) throws {
        let output = try resample(tone(frequency, rate: rate, seconds: 1), rate: rate, bufferLength: 512)
        #expect(decibels(output) < -60)
    }

    @Test(arguments: [100.0, 3000, 6000, 7500])
    func aToneOfSpeechKeepsItsLevel(frequency: Double) throws {
        let output = try resample(tone(frequency, rate: 48000, seconds: 1), rate: 48000, bufferLength: 512)
        #expect(abs(decibels(output) - -6) < 0.5)
    }

    @Test func theBufferLengthDoesNotChangeTheResult() throws {
        let input = tone(440, rate: 48000, seconds: 1)
        let whole = try resample(input, rate: 48000, bufferLength: input.count)
        for bufferLength in [1, 37, 512, 4096] {
            #expect(try resample(input, rate: 48000, bufferLength: bufferLength) == whole)
        }
    }

    @Test func channelsAreMixedToMono() throws {
        let left = tone(1000, rate: 48000, seconds: 1)
        let opposite = left.flatMap { [$0, -$0] }
        let same = left.flatMap { [$0, $0] }
        #expect(decibels(try resample(opposite, rate: 48000, bufferLength: 512, channels: 2)) < -90)
        #expect(try resample(same, rate: 48000, bufferLength: 512, channels: 2)
            == resample(left, rate: 48000, bufferLength: 512))
    }

    @Test func soundLouderThanFullScaleIsClipped() throws {
        let loud = tone(200, rate: 48000, seconds: 1).map { $0 * 6 }
        let output = try resample(loud, rate: 48000, bufferLength: 512)
        #expect(output.max() == Int16.max)
        #expect(output.min() == Int16.min)
        // Wrapped samples would jump across the whole range from one sample to the next.
        #expect(zip(output, output.dropFirst()).allSatisfy { abs(Int($0) - Int($1)) < 20000 })
    }

    @Test func aStreamWithoutSoundGivesNothing() throws {
        let resampler = try MicrophoneResampler(inputSampleRate: 48000, outputSampleRate: 16000)
        #expect(try resampler.finish().isEmpty)
    }

    // MARK: - Helpers

    /// A tone at half of full scale, -6 dB.
    private func tone(_ frequency: Double, rate: Double, seconds: Double) -> [Float] {
        (0..<Int(rate * seconds)).map { Float(0.5 * sin(2 * .pi * frequency * Double($0) / rate)) }
    }

    private func resample(_ input: [Float], rate: Double, bufferLength: Int, channels: Int = 1) throws -> [Int16] {
        let resampler = try MicrophoneResampler(inputSampleRate: rate, outputSampleRate: 16000)
        var data = Data()
        try input.withUnsafeBufferPointer { samples in
            let frames = samples.count / channels
            for start in stride(from: 0, to: frames, by: bufferLength) {
                data += try resampler.convert(
                    samples.baseAddress! + start * channels,
                    frameCount: min(bufferLength, frames - start),
                    channelCount: channels)
            }
        }
        data += try resampler.finish()
        return data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }

    /// The loudness of the middle of the signal, where 0 dB is a full-scale tone.
    private func decibels(_ samples: [Int16]) -> Double {
        let middle = samples.dropFirst(1600).dropLast(1600).map { Double($0) / 32768 }
        let power = middle.reduce(0) { $0 + $1 * $1 } / Double(middle.count)
        return 10 * log10(max(power * 2, 1e-12))
    }

    /// The level of the tone in the middle of the signal, and of everything else relative to that tone.
    private func fit(_ frequency: Double, in samples: [Int16]) -> (level: Double, distortion: Double) {
        let middle = samples.dropFirst(1600).dropLast(1600).map { Double($0) / 32768 }
        var ss = 0.0, cc = 0.0, sc = 0.0, sy = 0.0, cy = 0.0, total = 0.0
        for (index, value) in middle.enumerated() {
            let phase = 2 * .pi * frequency * Double(index) / 16000
            let s = sin(phase), c = cos(phase)
            ss += s * s; cc += c * c; sc += s * c; sy += s * value; cy += c * value; total += value * value
        }
        let determinant = ss * cc - sc * sc
        let a = (sy * cc - cy * sc) / determinant
        let b = (cy * ss - sy * sc) / determinant
        let explained = a * sy + b * cy
        return (10 * log10(a * a + b * b), 10 * log10(max(total - explained, 1e-12) / explained))
    }
}

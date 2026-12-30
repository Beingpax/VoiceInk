import AVFoundation
import Foundation
import Testing
@testable import VoiceInk

struct AACAudioEncoderTests {
    @Test func aRecordingBecomesAACOfTheSameLength() throws {
        let wav = TestAudio.wav(seconds: 10, sampleRate: 16_000, channels: 1)

        let aac = try AACAudioEncoder.transcodeToAAC(wav, inputExtension: "wav")

        #expect(String(decoding: aac.dropFirst(4).prefix(4), as: UTF8.self) == "ftyp")
        #expect(aac.count * 4 < wav.count)
        let format = try TestAudio.format(of: aac)
        #expect(abs(format.seconds - 10) < 0.2)
        #expect(format.sampleRate == 16_000)
        #expect(format.channels == 1)
    }

    // The input is read in pieces of 65,536 frames. An input that ends exactly on a piece must end cleanly too.
    @Test func anInputThatEndsOnAPieceBoundaryIsEncodedWhole() throws {
        let frames = 65_536 * 2
        let aac = try AACAudioEncoder.transcodeToAAC(
            TestAudio.wav(frames: frames, sampleRate: 16_000, channels: 1), inputExtension: "wav")

        #expect(abs(try TestAudio.format(of: aac).seconds - Double(frames) / 16_000) < 0.2)
    }

    @Test func anotherSampleRateAndStereoComeOutAsSixteenKilohertzMono() throws {
        let aac = try AACAudioEncoder.transcodeToAAC(
            TestAudio.wav(seconds: 3, sampleRate: 44_100, channels: 2), inputExtension: "wav")

        let format = try TestAudio.format(of: aac)
        #expect(abs(format.seconds - 3) < 0.2)
        #expect(format.sampleRate == 16_000)
        #expect(format.channels == 1)
    }

    // A FLAC written as a stream has no frame count in its header, and the file then reports a length of zero.
    @Test func anInputThatDoesNotSayItsLengthIsEncodedWhole() throws {
        let flac = try TestAudio.flacWithoutLength(seconds: 6)
        #expect(try TestAudio.reportedFrames(of: flac, extension: "flac") == 0)

        let aac = try AACAudioEncoder.transcodeToAAC(flac, inputExtension: "flac")

        #expect(abs(try TestAudio.format(of: aac).seconds - 6) < 0.2)
    }

    @Test func aRecordingWithNoAudioInItIsRefused() {
        let empty = TestAudio.wav(frames: 0, sampleRate: 16_000, channels: 1)
        #expect(throws: (any Error).self) { try AACAudioEncoder.transcodeToAAC(empty, inputExtension: "wav") }
    }

    @Test func inputThatIsNotAudioIsRefused() {
        let bytes = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        #expect(throws: (any Error).self) { try AACAudioEncoder.transcodeToAAC(bytes, inputExtension: "wav") }
    }
}

/// Audio made for tests: a tone with some noise on top, as 16-bit PCM in a WAV container.
enum TestAudio {
    static func wav(seconds: Int, sampleRate: Int, channels: Int) -> Data {
        wav(frames: seconds * sampleRate, sampleRate: sampleRate, channels: channels)
    }

    static func wav(frames: Int, sampleRate: Int, channels: Int) -> Data {
        var samples = Data(capacity: frames * channels * 2)
        var noise: UInt32 = 12345
        for index in 0..<frames {
            noise = noise &* 1_664_525 &+ 1_013_904_223
            let tone = sin(Double(index) * 2 * .pi * 220 / Double(sampleRate)) * 9000
            let sample = Int16(tone) &+ Int16(truncatingIfNeeded: Int32(noise >> 20) - 2048)
            for _ in 0..<channels {
                withUnsafeBytes(of: sample.littleEndian) { samples.append(contentsOf: $0) }
            }
        }
        var header = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) }
        }
        header.append(Data("RIFF".utf8))
        append(UInt32(36 + samples.count))
        header.append(Data("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(channels))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * channels * 2))
        append(UInt16(channels * 2))
        append(UInt16(16))
        header.append(Data("data".utf8))
        append(UInt32(samples.count))
        return header + samples
    }

    /// The same tone as FLAC, with the frame count in its header set to zero, as an encoder writing to a pipe
    /// leaves it. The count is the last 36 bits before the checksum of the first metadata block.
    static func flacWithoutLength(seconds: Int) throws -> Data {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("flac-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let wavURL = directory.appendingPathComponent("tone.wav")
        let flacURL = directory.appendingPathComponent("tone.flac")
        try wav(seconds: seconds, sampleRate: 16_000, channels: 1).write(to: wavURL)

        let input = try AVAudioFile(forReading: wavURL)
        let frames = AVAudioFrameCount(input.length)
        let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: frames)!
        try input.read(into: buffer)
        try AVAudioFile(
            forWriting: flacURL,
            settings: [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1],
            commonFormat: .pcmFormatFloat32, interleaved: false
        ).write(from: buffer)

        var flac = try Data(contentsOf: flacURL)
        flac[21] &= 0xF0
        flac.replaceSubrange(22..<26, with: [0, 0, 0, 0])
        return flac
    }

    static func reportedFrames(of audio: Data, extension fileExtension: String) throws -> Int64 {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("length-\(UUID().uuidString)").appendingPathExtension(fileExtension)
        try audio.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try AVAudioFile(forReading: url).length
    }

    static func format(of audio: Data) throws -> (seconds: Double, sampleRate: Double, channels: Int) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("check-\(UUID().uuidString).m4a")
        try audio.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forReading: url)
        let format = file.fileFormat
        return (Double(file.length) / format.sampleRate, format.sampleRate, Int(format.channelCount))
    }
}

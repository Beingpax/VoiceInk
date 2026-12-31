import Foundation
import Network
import Testing
@testable import VoiceInk

struct CompressedUploadTests {
    typealias Service = OpenAICompatibleTranscriptionService

    // MARK: - The setting

    private static func model(compressesAudio: Bool, port: UInt16 = 80) -> CustomCloudModel {
        CustomCloudModel(
            name: "local", displayName: "Local", description: "",
            apiEndpoint: "http://127.0.0.1:\(port)/v1/audio/transcriptions", modelName: "test",
            compressesAudio: compressesAudio)
    }

    @Test func aModelSavedBeforeTheSettingExistedDoesNotCompress() throws {
        let saved = """
            {"id": "22222222-3333-4444-8555-666666666666", "name": "old", "displayName": "Old", "description": "",
             "apiEndpoint": "https://example.com/v1/audio/transcriptions", "modelName": "whisper-1",
             "isMultilingualModel": true, "supportedLanguages": {"en": "English"}}
            """
        let model = try JSONDecoder().decode(CustomCloudModel.self, from: Data(saved.utf8))
        #expect(!model.compressesAudio)
    }

    @Test func theSettingSurvivesSavingAndLoading() throws {
        for compressesAudio in [true, false] {
            let saved = try JSONEncoder().encode(Self.model(compressesAudio: compressesAudio))
            #expect(try JSONDecoder().decode(CustomCloudModel.self, from: saved).compressesAudio == compressesAudio)
        }
    }

    @Test func aBackupKeepsTheSetting() throws {
        let backup = try JSONEncoder().encode(CustomModelBackup(model: Self.model(compressesAudio: true)))
        #expect(try JSONDecoder().decode(CustomModelBackup.self, from: backup).makeModel().compressesAudio)
    }

    @Test func aBackupMadeBeforeTheSettingExistedDoesNotCompress() throws {
        let backup = """
            {"id": "22222222-3333-4444-8555-666666666666", "name": "old", "displayName": "Old", "description": "",
             "apiEndpoint": "https://example.com/v1/audio/transcriptions", "modelName": "whisper-1",
             "isMultilingualModel": true, "supportedLanguages": {"en": "English"}}
            """
        let model = try JSONDecoder().decode(CustomModelBackup.self, from: Data(backup.utf8)).makeModel()
        #expect(!model.compressesAudio)
    }

    // MARK: - The file that is sent

    @Test func withoutTheSettingTheRecordingGoesAsItIs() throws {
        let recording = try Recording(seconds: 2)
        defer { recording.remove() }

        let file = try Service.uploadFile(from: recording.url, compressed: false)

        #expect(file.data == recording.data)
        #expect(file.fileName == recording.url.lastPathComponent)
        #expect(file.contentType == "audio/wav")
    }

    @Test func withTheSettingTheRecordingGoesAsAAC() throws {
        let recording = try Recording(seconds: 10)
        defer { recording.remove() }

        let file = try Service.uploadFile(from: recording.url, compressed: true)

        #expect(file.fileName == recording.url.deletingPathExtension().lastPathComponent + ".m4a")
        #expect(file.contentType == "audio/mp4")
        #expect(String(decoding: file.data.dropFirst(4).prefix(4), as: UTF8.self) == "ftyp")
        #expect(file.data.count * 4 < recording.data.count)
        #expect(abs(try TestAudio.format(of: file.data).seconds - 10) < 0.2)
    }

    @Test func aRecordingThatCannotBeEncodedGoesAsItIs() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("not-audio-\(UUID().uuidString).wav")
        let bytes = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try Service.uploadFile(from: url, compressed: true)

        #expect(file.data == bytes)
        #expect(file.fileName == url.lastPathComponent)
        #expect(file.contentType == "audio/wav")
    }

    @Test func aMissingRecordingIsReported() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).wav")
        for compressed in [true, false] {
            #expect(throws: CloudTranscriptionError.self) { try Service.uploadFile(from: url, compressed: compressed) }
        }
    }

    // MARK: - The request

    @Test func theRequestNamesTheFileAndItsTypeAsTheyAre() {
        let file = Service.UploadFile(data: Data("AUDIO".utf8), fileName: "rec.m4a", contentType: "audio/mp4")
        let body = Service.requestBody(
            file: file, modelName: "whisper-1", boundary: "B",
            context: TranscriptionRequestContext(language: "en", prompt: nil))
        let text = String(decoding: body, as: UTF8.self)

        #expect(text.contains("name=\"file\"; filename=\"rec.m4a\"\r\nContent-Type: audio/mp4\r\n\r\nAUDIO\r\n"))
        #expect(text.contains("name=\"model\"\r\n\r\nwhisper-1\r\n"))
        #expect(text.contains("name=\"language\"\r\n\r\nen\r\n"))
        #expect(text.hasSuffix("--B--\r\n"))
    }

    // The request of a model without the setting, byte for byte as it was before the setting existed.
    @Test func withoutTheSettingTheRequestIsWhatItAlwaysWas() throws {
        let recording = try Recording(seconds: 1)
        defer { recording.remove() }
        func part(_ name: String, _ value: String) -> String {
            "--B\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
        }
        var expected = Data(
            ("--B\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(recording.url.lastPathComponent)\"\r\n"
                + "Content-Type: audio/wav\r\n\r\n").utf8)
        expected.append(recording.data)
        expected.append(
            Data(
                ("\r\n" + part("model", "test") + part("response_format", "json") + part("temperature", "0")
                    + part("language", "en") + "--B--\r\n").utf8))

        let body = try Service.requestBody(
            audioURL: recording.url, model: Self.model(compressesAudio: false), boundary: "B",
            context: TranscriptionRequestContext(language: "en", prompt: nil))

        #expect(body == expected)
    }

    @Test func theModelsSettingDecidesWhatIsSent() throws {
        let recording = try Recording(seconds: 2)
        defer { recording.remove() }

        let body = try Service.requestBody(
            audioURL: recording.url, model: Self.model(compressesAudio: true), boundary: "B",
            context: TranscriptionRequestContext(language: nil, prompt: nil))
        let head = String(decoding: body.prefix(300), as: UTF8.self)

        let name = recording.url.deletingPathExtension().lastPathComponent
        #expect(head.contains("filename=\"\(name).m4a\"\r\nContent-Type: audio/mp4\r\n\r\n"))
        #expect(!head.contains("audio/wav"))
    }

    // The task is cancelled before the request is made: nothing must reach the server, not even a connection.
    @Test func aCancelledTaskDoesNotStartTheUpload() async throws {
        let recording = try Recording(seconds: 1)
        defer { recording.remove() }
        let server = try await ConnectionCounter.start()
        defer { server.stop() }
        let model = Self.model(compressesAudio: true, port: server.port)

        let task = Task { () -> (any Error)? in
            while !Task.isCancelled { await Task.yield() }
            do {
                _ = try await Service().transcribe(
                    audioURL: recording.url, model: model,
                    context: TranscriptionRequestContext(language: nil, prompt: nil), timeout: 5)
                return nil
            } catch {
                return error
            }
        }
        task.cancel()

        #expect(await task.value is CancellationError)
        try await Task.sleep(for: .milliseconds(300))
        #expect(server.connections == 0)
    }

    // MARK: - Helpers

    /// A recording on disk, as the recorder writes it: 16 kHz, mono, 16-bit.
    private struct Recording {
        let url: URL
        let data: Data

        init(seconds: Int) throws {
            data = TestAudio.wav(seconds: seconds, sampleRate: 16_000, channels: 1)
            url = FileManager.default.temporaryDirectory.appendingPathComponent("recording-\(UUID().uuidString).wav")
            try data.write(to: url)
        }

        func remove() { try? FileManager.default.removeItem(at: url) }
    }
}

/// A server on this machine that only counts the connections made to it.
private final class ConnectionCounter: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "ConnectionCounter")
    private var count = 0

    var port: UInt16 { listener.port?.rawValue ?? 0 }
    var connections: Int { queue.sync { count } }

    private init(listener: NWListener) {
        self.listener = listener
    }

    static func start() async throws -> ConnectionCounter {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let server = ConnectionCounter(listener: try NWListener(using: parameters))
        server.listener.newConnectionHandler = { [server] connection in
            server.count += 1
            connection.cancel()
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            server.listener.stateUpdateHandler = { [server] state in
                switch state {
                case .ready:
                    server.listener.stateUpdateHandler = nil
                    continuation.resume()
                case .failed(let error):
                    server.listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            server.listener.start(queue: server.queue)
        }
        return server
    }

    func stop() {
        listener.cancel()
    }
}

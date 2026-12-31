import Foundation
import Network
import Testing
@testable import VoiceInk

/// Sends a recording through the real upload code to a server on this machine that answers 500 with an empty body.
struct TranscriptionUploadFailureTests {
    // Far more than a local connection can hold in its buffers, so the upload cannot finish unread.
    private static let largeUpload = 24 * 1024 * 1024

    @Test func anEmptyAnswerDuringTheUploadIsReportedAsUnfinished() async throws {
        let server = try await EmptyErrorServer.start(answeringAfter: 64 * 1024)
        defer { server.stop() }

        let message = try await Self.failureMessage(from: server, audioBytes: Self.largeUpload)

        #expect(message?.isEmpty == false)
    }

    @Test func anEmptyAnswerAfterTheWholeUploadAddsNothing() async throws {
        let server = try await EmptyErrorServer.start(answeringAfter: nil)
        defer { server.stop() }

        let message = try await Self.failureMessage(from: server, audioBytes: 256 * 1024)

        #expect(message?.isEmpty == true)
    }

    /// The message of the 500 the upload ends with, or nil when it ended any other way.
    private static func failureMessage(from server: EmptyErrorServer, audioBytes: Int) async throws -> String? {
        let audioURL = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString).wav")
        try Data(count: audioBytes).write(to: audioURL)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let model = CustomCloudModel(
            name: "local", displayName: "Local", description: "",
            apiEndpoint: "http://127.0.0.1:\(server.port)/v1/audio/transcriptions", modelName: "test")

        do {
            _ = try await OpenAICompatibleTranscriptionService().transcribe(
                audioURL: audioURL, model: model, context: TranscriptionRequestContext(language: nil, prompt: nil),
                timeout: 30)
        } catch CloudTranscriptionError.apiRequestFailed(statusCode: 500, message: let message) {
            return message
        }
        return nil
    }
}

/// Answers every request with `500` and no body: after the whole request, or once the given number of
/// bytes has arrived. In the second case it goes on taking the upload, but slowly: a client that cannot
/// send at all does not get to read the answer, and one that sends freely would finish.
private final class EmptyErrorServer: @unchecked Sendable {
    private let listener: NWListener
    private let answerAfter: Int?
    private let queue = DispatchQueue(label: "EmptyErrorServer")
    private var connections: [NWConnection] = []

    var port: UInt16 { listener.port?.rawValue ?? 0 }

    private init(listener: NWListener, answerAfter: Int?) {
        self.listener = listener
        self.answerAfter = answerAfter
    }

    static func start(answeringAfter answerAfter: Int?) async throws -> EmptyErrorServer {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let server = EmptyErrorServer(listener: try NWListener(using: parameters), answerAfter: answerAfter)
        server.listener.newConnectionHandler = { [server] connection in server.serve(connection) }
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
        queue.async {
            self.connections.forEach { $0.cancel() }
            self.listener.cancel()
        }
    }

    private func serve(_ connection: NWConnection) {
        connections.append(connection)
        connection.start(queue: queue)
        receive(on: connection, received: Data(), answered: false)
    }

    private func receive(on connection: NWConnection, received: Data, answered: Bool) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            guard !isComplete, error == nil else { return }
            if answered {
                queue.asyncAfter(deadline: .now() + .milliseconds(10)) {
                    self.receive(on: connection, received: Data(), answered: true)
                }
                return
            }
            var received = received
            received.append(data ?? Data())
            let enough = hasEnough(received)
            if enough {
                let answer = "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in })
            }
            receive(on: connection, received: enough ? Data() : received, answered: enough)
        }
    }

    private func hasEnough(_ received: Data) -> Bool {
        if let answerAfter { return received.count >= answerAfter }
        guard let headerEnd = received.range(of: Data("\r\n\r\n".utf8)),
            let headers = String(data: received[..<headerEnd.lowerBound], encoding: .utf8),
            let lengthLine = headers.split(separator: "\r\n").first(where: {
                $0.lowercased().hasPrefix("content-length:")
            }),
            let length = Int(lengthLine.split(separator: ":")[1].trimmingCharacters(in: .whitespaces))
        else { return false }
        return received.count >= headerEnd.upperBound + length
    }
}

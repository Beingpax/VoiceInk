import Foundation

class OpenAICompatibleTranscriptionService {
    func transcribe(
        audioURL: URL, model: CustomCloudModel, context: TranscriptionRequestContext, timeout: TimeInterval
    ) async throws -> String {
        guard let url = URL(string: model.apiEndpoint) else {
            throw NSError(
                domain: "CustomWhisperTranscriptionService", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid API endpoint URL"])
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(model.apiKey)", forHTTPHeaderField: "Authorization")

        let body = try Self.requestBody(audioURL: audioURL, model: model, boundary: boundary, context: context)
        // Encoding takes a moment. A task cancelled meanwhile must not start its upload.
        try Task.checkCancellation()
        // Ephemeral session per request: the shared session persists Alt-Svc and upgrades
        // new connections to HTTP/3, but QUIC bulk uploads blackhole behind VPNs that drop
        // full-size UDP datagrams (e.g. GlobalProtect), timing out large audio uploads.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.upload(for: request, from: body)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw CloudTranscriptionError.networkError(URLError(.badServerResponse))
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let errorMessage = String(data: data, encoding: .utf8) ?? "No error message"
            throw CloudTranscriptionError.apiRequestFailed(statusCode: httpResponse.statusCode, message: errorMessage)
        }

        do {
            return try JSONDecoder().decode(TranscriptionResponse.self, from: data).text
        } catch {
            throw CloudTranscriptionError.noTranscriptionReturned
        }
    }

    /// The file part of the request.
    struct UploadFile: Equatable {
        let data: Data
        let fileName: String
        let contentType: String
    }

    /// The recording as it is, or as AAC when the model compresses its uploads. A recording that cannot be
    /// encoded goes as it is: the encoder has logged why.
    static func uploadFile(from audioURL: URL, compressed: Bool) throws -> UploadFile {
        guard let audioData = try? Data(contentsOf: audioURL) else {
            throw CloudTranscriptionError.audioFileNotFound
        }
        if compressed,
            let aacData = try? AACAudioEncoder.transcodeToAAC(audioData, inputExtension: audioURL.pathExtension)
        {
            let name = audioURL.deletingPathExtension().lastPathComponent
            return UploadFile(data: aacData, fileName: "\(name).m4a", contentType: "audio/mp4")
        }
        return UploadFile(data: audioData, fileName: audioURL.lastPathComponent, contentType: "audio/wav")
    }

    /// The body of the request for this model: the recording as the model wants it sent, then the form fields.
    static func requestBody(
        audioURL: URL, model: CustomCloudModel, boundary: String, context: TranscriptionRequestContext
    ) throws -> Data {
        let file = try uploadFile(from: audioURL, compressed: model.compressesAudio)
        return requestBody(file: file, modelName: model.modelName, boundary: boundary, context: context)
    }

    static func requestBody(
        file: UploadFile, modelName: String, boundary: String, context: TranscriptionRequestContext
    ) -> Data {
        let selectedLanguage = context.language ?? "auto"
        let crlf = "\r\n"
        var body = Data()

        func append(_ string: String) { body.append(string.data(using: .utf8)!) }
        func field(_ name: String, _ value: String) {
            append("--\(boundary)\(crlf)")
            append("Content-Disposition: form-data; name=\"\(name)\"\(crlf)\(crlf)")
            body.append(value.data(using: .utf8)!)
            append(crlf)
        }

        append("--\(boundary)\(crlf)")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(file.fileName)\"\(crlf)")
        append("Content-Type: \(file.contentType)\(crlf)\(crlf)")
        body.append(file.data)
        append(crlf)

        field("model", modelName)
        field("response_format", "json")
        field("temperature", "0")

        if selectedLanguage != "auto" && !selectedLanguage.isEmpty {
            field("language", selectedLanguage)
        }

        append("--\(boundary)--\(crlf)")
        return body
    }

    private struct TranscriptionResponse: Decodable {
        let text: String
        let language: String?
        let duration: Double?
    }
}

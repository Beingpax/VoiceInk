import Foundation

/// Multipart request for a Scribe transcription. Keep the fallback's dictation options on the wire.
public enum ScribeBatchRequest {
    public static let endpoint = URL(string: "https://api.elevenlabs.io/v1/speech-to-text")!

    public static func build(
        audio: Data, fileName: String, apiKey: String, model: String, language: String?,
        keyterms: [String], noVerbatim: Bool, timeout: TimeInterval,
        endpoint: URL = ScribeBatchRequest.endpoint, boundary: String = "oklabs-\(UUID().uuidString)"
    ) -> URLRequest {
        var body = Data()
        func append(_ value: String) {
            body.append(contentsOf: value.utf8)
        }
        func field(_ name: String, _ value: String) {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }

        let safeFileName = fileName.replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeFileName)\"\r\n")
        append("Content-Type: audio/wav\r\n\r\n")
        body.append(audio)
        append("\r\n")
        field("model_id", model)
        field("temperature", "0.0")
        field("tag_audio_events", "false")
        if let language = ScribeURL.normalizedLanguage(language) { field("language_code", language) }
        field("no_verbatim", noVerbatim ? "true" : "false")
        for term in Keyterms.limit(keyterms, limits: .batch).terms {
            field("keyterms", term)
        }
        append("--\(boundary)--\r\n")

        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.httpBody = body
        return request
    }
}

import Foundation

/// Reasoning models (GPT-5 and later, on OpenAI or Azure OpenAI) accept only the default sampling
/// temperature and answer anything else with HTTP 400. A custom endpoint can't be recognised by its
/// model name, since Azure deployment names are chosen by the user, so the request goes out with the
/// preferred temperature first and is repeated once with the default when the server rejects it.
enum TemperatureFallback {
    static let preferred = 0.3
    static let serverDefault = 1.0

    /// Words an endpoint uses to say that a value is refused: "unsupported", "does not support",
    /// "only the default (1) value is supported", "only 1 is allowed".
    private static let rejectionWords = ["support", "only"]

    /// True for the "unsupported temperature" answer of an OpenAI-compatible endpoint: an HTTP 400
    /// whose error names `temperature` as its parameter, or whose text names it and says that the
    /// value is refused. A body that only mentions the word, such as an echo of the request, is not one.
    static func isRejectedTemperature(statusCode: Int, message: String) -> Bool {
        guard statusCode == 400 else { return false }
        if errorParameter(in: message)?.lowercased() == "temperature" { return true }

        let text = message.lowercased()
        return text.contains("temperature") && rejectionWords.contains { text.contains($0) }
    }

    /// `error.param` of an OpenAI-style error body.
    private static func errorParameter(in message: String) -> String? {
        guard let body = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any],
            let error = body["error"] as? [String: Any]
        else { return nil }
        return error["param"] as? String
    }

    /// Sends `request` with the preferred temperature and, when `isRejected` recognises the failure,
    /// once more with the server default. Any other failure, and a failure of the second attempt,
    /// is thrown unchanged.
    static func run<Output>(
        _ request: (_ temperature: Double) async throws -> Output,
        isRejected: (Error) -> Bool
    ) async throws -> Output {
        do {
            return try await request(preferred)
        } catch let error where isRejected(error) {
            return try await request(serverDefault)
        }
    }
}

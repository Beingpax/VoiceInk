import Foundation

/// Reasoning models (GPT-5 and later, on OpenAI or Azure OpenAI) accept only the default sampling
/// temperature and answer anything else with HTTP 400. A custom endpoint can't be recognised by its
/// model name, since Azure deployment names are chosen by the user, so the request goes out with the
/// preferred temperature first and is repeated once with the default when the server rejects it.
enum TemperatureFallback {
    static let preferred = 0.3
    static let serverDefault = 1.0

    /// True for the "unsupported temperature" answer of an OpenAI-compatible endpoint.
    static func isRejectedTemperature(statusCode: Int, message: String) -> Bool {
        statusCode == 400 && message.range(of: "temperature", options: .caseInsensitive) != nil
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

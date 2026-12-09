import Foundation

/// Routes catalog-backed models through the shared transcribe.cpp runtime.
final class TranscribeCppTranscriptionService: TranscriptionService, @unchecked Sendable {
    private let offlineService = OfflineTranscribeCppService()

    func loadModel(for model: TranscribeCppModel) async throws {
        guard TranscribeCppModelCatalog.artifact(for: model.name) != nil else {
            throw unsupportedModelError(model.name)
        }
        try await offlineService.loadModel(for: model)
    }

    func transcribe(
        audioURL: URL,
        model: any TranscriptionModel,
        context: TranscriptionRequestContext
    ) async throws -> String {
        guard let transcribeCppModel = model as? TranscribeCppModel else {
            throw NSError(
                domain: "TranscribeCppTranscriptionService",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Unsupported transcription model"]
            )
        }

        guard TranscribeCppModelCatalog.artifact(for: transcribeCppModel.name) != nil else {
            throw unsupportedModelError(transcribeCppModel.name)
        }
        return try await offlineService.transcribe(
            audioURL: audioURL,
            model: transcribeCppModel,
            context: context
        )
    }

    func transcribeWords(
        samples: [Float],
        model: TranscribeCppModel,
        language: String?
    ) async throws -> (text: String, words: [TimedWord]) {
        try await offlineService.transcribeWords(samples: samples, model: model, language: language)
    }

    func beginHold(for model: TranscribeCppModel) async throws {
        try await offlineService.beginHold(for: model)
    }

    func endHold(named modelName: String) {
        offlineService.endHold(named: modelName)
    }

    func supportsWordTimings(for model: TranscribeCppModel) async throws -> Bool {
        try await offlineService.supportsWordTimings(for: model)
    }

    func cleanup() {
        offlineService.cleanup()
    }

    func unloadIdleModel() {
        offlineService.unloadIdleModel()
    }

    private func unsupportedModelError(_ modelName: String) -> NSError {
        NSError(
            domain: "TranscribeCppTranscriptionService",
            code: -2,
            userInfo: [NSLocalizedDescriptionKey: "No transcribe.cpp service is registered for \(modelName)"]
        )
    }
}

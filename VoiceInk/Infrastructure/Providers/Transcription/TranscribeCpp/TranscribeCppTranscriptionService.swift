import FluidAudio
import Foundation
import os

/// Routes catalog-backed models through the shared transcribe.cpp runtime, or the GPU engine for Cohere models that have it.
final class TranscribeCppTranscriptionService: TranscriptionService, @unchecked Sendable {
    private let offlineService = OfflineTranscribeCppService()
    private let metalService = CohereMetalTranscriptionService()
    private let audioConverter = AudioConverter()
    private let lock = NSLock()
    // Live-session holds per engine, so each end goes to the engine that took it.
    private var metalHolds: [String: Int] = [:]
    private var offlineHolds: [String: Int] = [:]
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscribeCppTranscriptionService")

    func loadModel(for model: TranscribeCppModel) async throws {
        if let bundle = CohereMetalSupport.activeBundle(for: model.name) {
            try await metalService.beginHold(bundle)
            metalService.endHold()
            return
        }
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

        if let bundle = CohereMetalSupport.activeBundle(for: transcribeCppModel.name) {
            let samples = try audioConverter.resampleAudioFile(audioURL)
            do {
                let text = try await metalService.transcribe(
                    samples: samples,
                    bundle: bundle,
                    language: Self.cohereLanguage(context.language, for: transcribeCppModel)
                )
                CohereMetalSupport.recordSuccess()
                return text
            } catch {
                try handleMetalFailure(error, for: transcribeCppModel)
            }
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
        if let bundle = CohereMetalSupport.activeBundle(for: model.name) {
            do {
                let result = try await metalService.transcribeWords(
                    samples: samples,
                    bundle: bundle,
                    language: Self.cohereLanguage(language, for: model)
                )
                CohereMetalSupport.recordSuccess()
                return result
            } catch {
                try handleMetalFailure(error, for: model)
                try await moveHoldToOffline(model)
            }
        }
        return try await offlineService.transcribeWords(samples: samples, model: model, language: language)
    }

    func beginHold(for model: TranscribeCppModel) async throws {
        if let bundle = CohereMetalSupport.activeBundle(for: model.name) {
            try await metalService.beginHold(bundle)
            lock.withLock { metalHolds[model.name, default: 0] += 1 }
            return
        }
        try await offlineService.beginHold(for: model)
        lock.withLock { offlineHolds[model.name, default: 0] += 1 }
    }

    func endHold(named modelName: String) {
        let (metal, offline): (Bool, Bool) = lock.withLock {
            if let count = metalHolds[modelName], count > 0 {
                metalHolds[modelName] = count > 1 ? count - 1 : nil
                return (true, false)
            }
            if let count = offlineHolds[modelName], count > 0 {
                offlineHolds[modelName] = count > 1 ? count - 1 : nil
                return (false, true)
            }
            return (false, false)
        }
        if metal { metalService.endHold() }
        if offline { offlineService.endHold(named: modelName) }
    }

    func supportsWordTimings(for model: TranscribeCppModel) async throws -> Bool {
        // Every GPU bundle ships the word timestamp heads.
        if CohereMetalSupport.activeBundle(for: model.name) != nil { return true }
        return try await offlineService.supportsWordTimings(for: model)
    }

    /// Readies the GPU engine as a recording starts, so the transcription after it runs on warm clocks.
    func prepareForRecording(_ model: TranscribeCppModel) async {
        guard let bundle = CohereMetalSupport.activeBundle(for: model.name) else { return }
        await metalService.prepareForRecording(bundle)
    }

    func endRecording() async {
        await metalService.endRecording()
    }

    func cleanup() async {
        offlineService.cleanup()
        // A cancelled recording never reaches transcribe, so its hold and keep-warm end here.
        await metalService.endRecording()
        await metalService.unloadAndWait()
    }

    // MARK: - Fallback

    /// Falls back to the GGUF when it's installed, else rethrows; repeated failures turn the GPU engine off.
    private func handleMetalFailure(_ error: Error, for model: TranscribeCppModel) throws {
        if error is CancellationError { throw error }
        logger.error("Cohere GPU engine failed for \(model.name, privacy: .public): \(error, privacy: .public)")
        metalService.unload()
        let hasFallback = TranscribeCppModelCatalog.artifact(for: model.name)?.installedModelFileURL != nil
        if CohereMetalSupport.recordFailure() {
            Task { @MainActor in
                TranscribeCppModelManager.shared.metalEngineDidFail(model, hasFallback: hasFallback)
            }
        }
        guard hasFallback else { throw error }
    }

    private func moveHoldToOffline(_ model: TranscribeCppModel) async throws {
        let count = lock.withLock { metalHolds.removeValue(forKey: model.name) ?? 0 }
        for _ in 0..<count { metalService.endHold() }
        for _ in 0..<count {
            try await offlineService.beginHold(for: model)
            lock.withLock { offlineHolds[model.name, default: 0] += 1 }
        }
    }

    /// Cohere's language code, or auto when the selection isn't one of its languages.
    static func cohereLanguage(_ language: String?, for model: TranscribeCppModel) -> String {
        let compatible = TranscriptionLanguageSupport.validLanguageOrFallback(language, for: model)
        let code = compatible.split(separator: "-").first.map { String($0).lowercased() } ?? "auto"
        return model.supportedLanguages[code] != nil && code != "auto" ? code : "auto"
    }

    /// Both engines skip a model in use; the GPU engine's load in progress finishes and stays.
    func unloadIdleModel() async {
        offlineService.unloadIdleModel()
        await metalService.unloadAndWait()
    }

    private func unsupportedModelError(_ modelName: String) -> NSError {
        NSError(
            domain: "TranscribeCppTranscriptionService",
            code: -2,
            userInfo: [NSLocalizedDescriptionKey: "No transcribe.cpp service is registered for \(modelName)"]
        )
    }
}

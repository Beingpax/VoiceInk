import Atomics
import FluidAudio
import Foundation
import os

/// Runs Telegram TinyASR language packs through the tinyasr runtime.
final class TinyASRTranscriptionService: TranscriptionService, @unchecked Sendable {
    // tinyasr is not thread-safe per object, so the recognizer and the identifier below are only touched on this
    // queue, one block at a time. Its own parallel steps run on the threads tinyasr_set_threads allows.
    private let queue = DispatchQueue(label: "com.prakashjoshipax.voiceink.tinyasr", qos: .userInitiated)
    // Guarded by `queue`; read in deinit only once no block can hold the service.
    private var loadedPackName: String?
    private var recognizer: TinyASRRecognizer?
    private var languageIdentifier: TinyASRLanguageIdentifier?
    private var notificationObservers: [NSObjectProtocol] = []
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private let audioConverter = AudioConverter()
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TinyASRTranscriptionService")

    init() {
        let center = NotificationCenter.default
        notificationObservers.append(
            center.addObserver(forName: .didChangeModel, object: nil, queue: nil) { [weak self] notification in
                guard let modelName = notification.userInfo?["modelName"] as? String else { return }
                self?.unload(unlessSelectedModelIs: modelName)
            }
        )
        notificationObservers.append(
            center.addObserver(forName: .tinyASRModelDeleted, object: nil, queue: nil) { [weak self] notification in
                guard let modelName = notification.userInfo?["modelName"] as? String else {
                    self?.unload()
                    return
                }
                self?.unload(modelNamed: modelName)
            }
        )

        let pressureSource = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .global(qos: .utility)
        )
        pressureSource.setEventHandler { [weak self] in self?.unload() }
        pressureSource.resume()
        memoryPressureSource = pressureSource
    }

    deinit {
        memoryPressureSource?.cancel()
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Loads the pack now, so the transcription after a recording does not wait for it.
    func loadModel(for model: TinyASRModel) async throws {
        guard let pack = TinyASRModelCatalog.pack(for: model.name) else { throw Self.unsupportedModelError(model.name) }
        guard pack.isInstalled, TinyASRModelCatalog.sharedAssets.allSatisfy(\.isInstalled) else {
            throw TinyASRError.modelNotInstalled(model.displayName)
        }
        try await onQueue { [self] in _ = try loadedRecognizer(for: pack) }
    }

    func transcribe(
        audioURL: URL,
        model: any TranscriptionModel,
        context: TranscriptionRequestContext
    ) async throws -> String {
        guard let model = model as? TinyASRModel, let pack = TinyASRModelCatalog.pack(for: model.name) else {
            throw Self.unsupportedModelError(model.name)
        }
        guard pack.isInstalled, TinyASRModelCatalog.sharedAssets.allSatisfy(\.isInstalled) else {
            throw TinyASRError.modelNotInstalled(model.displayName)
        }

        // The queue's threads carry no Swift task, so cancellation reaches the recognizer through a flag.
        let isCancelled = ManagedAtomic(false)
        // The pipeline corrects the vocabulary afterwards; biasing is what makes the model say the words right.
        let vocabulary = context.vocabulary?.terms.joined(separator: ", ")
        let language = TranscriptionLanguageSupport.validLanguageOrFallback(context.language, for: model)

        return try await withTaskCancellationHandler {
            try await onQueue { [self] in
                let startedAt = ContinuousClock.now
                let samples = try audioConverter.resampleAudioFile(audioURL)
                let recognizer = try loadedRecognizer(for: pack)
                let languageCode = try languageCode(for: language, recognizer: recognizer, samples: samples)
                let words = try recognizer.transcribe(samples: samples, language: languageCode, context: vocabulary) {
                    isCancelled.load(ordering: .relaxed)
                }
                logger.notice(
                    "\(pack.name, privacy: .public) transcribed \(samples.count, privacy: .public) samples in \(startedAt.duration(to: .now).formatted(.units(allowed: [.seconds], width: .narrow)), privacy: .public)"
                )
                return Self.finalText(words.joinedText)
            }
        } onCancel: {
            isCancelled.store(true, ordering: .relaxed)
        }
    }

    func cleanup() {
        unload()
    }

    // MARK: - Runtime

    /// The recognizer for a pack, loading it or swapping out the pack loaded before it.
    private func loadedRecognizer(for pack: TinyASRLanguagePack) throws -> TinyASRRecognizer {
        if let recognizer, loadedPackName == pack.modelName { return recognizer }
        recognizer = nil
        let modelURL = pack.installedFileURL
        let vadURL = TinyASRModelCatalog.voiceActivityDetection.installedFileURL

        let startedAt = ContinuousClock.now
        let loaded = try TinyASRRecognizer.load(modelURL: modelURL, voiceActivityDetectionURL: vadURL)
        recognizer = loaded
        loadedPackName = pack.modelName
        logger.notice(
            "\(pack.name, privacy: .public) loaded in \(startedAt.duration(to: .now).formatted(.units(allowed: [.seconds], width: .narrow)), privacy: .public)"
        )
        return loaded
    }

    /// The model's code for the selected language. "auto" lets tinylid pick among the pack's languages.
    private func languageCode(
        for selection: String, recognizer: TinyASRRecognizer, samples: [Float]
    ) throws -> String {
        if selection != "auto", let code = TinyASRLanguageResolution.modelCode(for: selection, in: recognizer.languages) {
            return code
        }
        guard recognizer.languages.count > 1 else { return recognizer.languages[0] }

        let identifier = try loadedLanguageIdentifier()
        // The first minute is what tinylid listens to; more audio only slows the check down.
        let opening = Array(samples.prefix(16_000 * 60))
        if let detected = identifier.detectLanguage(in: opening, candidates: recognizer.languages) {
            logger.notice(
                "TinyASR detected \(detected.code, privacy: .public) with probability \(detected.probability, format: .fixed(precision: 2), privacy: .public)"
            )
            return detected.code
        }
        // Without speech the result is empty whatever the language; pick one the model has.
        return TinyASRLanguageResolution.modelCode(for: "en", in: recognizer.languages) ?? recognizer.languages[0]
    }

    private func loadedLanguageIdentifier() throws -> TinyASRLanguageIdentifier {
        if let languageIdentifier { return languageIdentifier }
        let asset = TinyASRModelCatalog.languageIdentification
        guard asset.isInstalled, TinyASRModelCatalog.voiceActivityDetection.isInstalled else {
            throw TinyASRError.modelNotInstalled(asset.installedFileName)
        }
        let loaded = try TinyASRLanguageIdentifier.load(
            modelURL: asset.installedFileURL,
            voiceActivityDetectionURL: TinyASRModelCatalog.voiceActivityDetection.installedFileURL
        )
        languageIdentifier = loaded
        return loaded
    }

    private func unload() {
        queue.async { [weak self] in
            self?.recognizer = nil
            self?.loadedPackName = nil
            self?.languageIdentifier = nil
        }
    }

    private func unload(unlessSelectedModelIs modelName: String) {
        queue.async { [weak self] in
            guard let self, self.loadedPackName != modelName else { return }
            self.recognizer = nil
            self.loadedPackName = nil
        }
    }

    private func unload(modelNamed modelName: String) {
        queue.async { [weak self] in
            guard let self, self.loadedPackName == modelName else { return }
            self.recognizer = nil
            self.loadedPackName = nil
        }
    }

    private func onQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    /// tinyasr marks an unfinished last sentence by ending it with "..."; a dictation ends when the speaker stops,
    /// so the marker would only look like a typo.
    static func finalText(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("...") { text.removeLast(3) }
        return text
    }

    private static func unsupportedModelError(_ modelName: String) -> NSError {
        NSError(
            domain: "TinyASRTranscriptionService",
            code: -2,
            userInfo: [NSLocalizedDescriptionKey: "No TinyASR language pack is registered for \(modelName)"]
        )
    }
}

import CohereMetal
import Foundation
import os

/// Runs Cohere Transcribe models on the GPU with cohere-metal's hand-written Metal kernels.
final class CohereMetalTranscriptionService: @unchecked Sendable {
    private struct Loaded {
        let modelName: String
        let transcriber: CohereTranscriber
    }

    // Keep-warm saves about 50 ms on Cohere 2 but costs power, so it stops after two minutes.
    private static let keepWarmLimit: Duration = .seconds(120)

    private let lock = NSLock()
    private var loaded: Loaded?
    // A load in progress, so callers that arrive meanwhile share it instead of loading again.
    private var pendingLoad: (modelName: String, task: Task<CohereTranscriber, Error>)?
    // The last teardown, so loads and later unloads wait until its GPU buffers are free.
    private var teardown: Task<Void, Never>?
    private var activeCount = 0
    // A recording holds the engine from start to transcription, so it stays loaded and warm.
    private var recordingHold = false
    // The engine warmed for this recording, so ending it stops that loop even after a model change.
    private var warmTranscriber: CohereTranscriber?
    // Bumped whenever a recording ends, so a slow prepare can't outlive it.
    private var recordingGeneration = 0
    private var keepWarmStopTask: Task<Void, Never>?
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var observers: [NSObjectProtocol] = []
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "CohereMetal")

    init() {
        let pressureSource = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
        pressureSource.setEventHandler { [weak self] in self?.unload() }
        pressureSource.resume()
        memoryPressureSource = pressureSource

        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: .didChangeModel, object: nil, queue: nil) { [weak self] notification in
                guard let name = notification.userInfo?["modelName"] as? String else { return }
                self?.unload { $0 != name }
            }
        )
        observers.append(
            center.addObserver(forName: .transcribeCppModelDeleted, object: nil, queue: nil) { [weak self] notification in
                let name = notification.userInfo?["modelName"] as? String
                self?.unload { name == nil || $0 == name }
            }
        )
    }

    deinit {
        memoryPressureSource?.cancel()
        observers.forEach(NotificationCenter.default.removeObserver)
        keepWarmStopTask?.cancel()
    }

    // MARK: - Transcription

    func transcribe(samples: [Float], bundle: CohereMetalBundle, language: String) async throws -> String {
        let transcriber = try await acquire(bundle)
        defer { release() }
        await endRecording()
        // The load and the engine ignore cancellation.
        try Task.checkCancellation()
        let startedAt = ContinuousClock.now
        let transcript = try await transcriber.transcribe(samples, mode: .clean, language: language, timestamps: false)
        try Task.checkCancellation()
        logger.notice(
            "\(bundle.modelName, privacy: .public) on GPU: \(samples.count, privacy: .public) samples in \(startedAt.duration(to: .now).formatted(.units(allowed: [.milliseconds], width: .narrow)), privacy: .public)"
        )
        return transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Transcribes with word timings for live word-agreement streaming.
    func transcribeWords(samples: [Float], bundle: CohereMetalBundle, language: String) async throws -> (text: String, words: [TimedWord]) {
        let transcriber = try await acquire(bundle)
        defer { release() }
        try Task.checkCancellation()
        // Chinese and Japanese are timed by token, which cohere-metal doesn't do yet.
        let timed = language != "zh" && language != "ja"
        let transcript = try await transcriber.transcribe(samples, mode: .clean, language: language, timestamps: timed)
        try Task.checkCancellation()
        let words = transcript.words.compactMap { word -> TimedWord? in
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return TimedWord(text: text, startTime: word.start, endTime: word.end)
        }
        return (transcript.text.trimmingCharacters(in: .whitespacesAndNewlines), words)
    }

    // MARK: - Lifecycle

    /// Loads the engine for a recording and keeps the GPU clocks up until it is transcribed or cancelled.
    func prepareForRecording(_ bundle: CohereMetalBundle) async {
        await endRecording()
        let generation = lock.withLock { recordingGeneration }
        guard let transcriber = try? await acquire(bundle) else { return }
        let isCurrent = lock.withLock { () -> Bool in
            guard recordingGeneration == generation, !recordingHold else { return false }
            recordingHold = true
            warmTranscriber = transcriber
            keepWarmStopTask?.cancel()
            keepWarmStopTask = Task { [weak self] in
                try? await Task.sleep(for: Self.keepWarmLimit)
                guard !Task.isCancelled else { return }
                await self?.endRecording()
            }
            return true
        }
        guard isCurrent else {
            release()
            return
        }
        await transcriber.startKeepingWarm()
        // The recording may have ended while the loop started.
        if lock.withLock({ recordingGeneration != generation }) {
            await transcriber.stopKeepingWarm()
        }
    }

    /// Stops keeping the GPU warm and drops the recording's hold on the engine.
    func endRecording() async {
        let transcriber: CohereTranscriber? = lock.withLock {
            recordingGeneration += 1
            guard recordingHold else { return nil }
            recordingHold = false
            keepWarmStopTask?.cancel()
            keepWarmStopTask = nil
            defer { warmTranscriber = nil }
            return warmTranscriber
        }
        guard let transcriber else { return }
        await transcriber.stopKeepingWarm()
        release()
    }

    /// Keeps the engine loaded across live passes; balance with `endHold()`.
    func beginHold(_ bundle: CohereMetalBundle) async throws {
        _ = try await acquire(bundle)
    }

    func endHold() {
        release()
    }

    func unload() {
        unload { _ in true }
    }

    /// Returns once the GPU buffers are free. Idle eviction belongs to `IdleModelUnloadCoordinator`.
    func unloadAndWait() async {
        unload()
        await lock.withLock { teardown }?.value
    }

    private func unload(where shouldUnload: (String) -> Bool) {
        let didUnload = lock.withLock { () -> Bool in
            guard let loaded, shouldUnload(loaded.modelName), activeCount == 0 else { return false }
            self.loaded = nil
            tearDown(loaded.transcriber)
            return true
        }
        if didUnload { logger.notice("Cohere GPU engine unloaded") }
    }

    /// Call with the lock held.
    private func tearDown(_ transcriber: CohereTranscriber) {
        teardown = Task { [previous = teardown] in
            await previous?.value
            await transcriber.unload()
        }
    }

    private func acquire(_ bundle: CohereMetalBundle) async throws -> CohereTranscriber {
        let startedAt = ContinuousClock.now
        enum Source {
            case ready(CohereTranscriber)
            case loading(Task<CohereTranscriber, Error>)
        }
        let source: Source = lock.withLock {
            if let loaded, loaded.modelName == bundle.modelName {
                activeCount += 1
                return .ready(loaded.transcriber)
            }
            if let pendingLoad, pendingLoad.modelName == bundle.modelName {
                return .loading(pendingLoad.task)
            }
            let folder = bundle.directory
            let task = Task.detached(priority: .userInitiated) { [teardown] in
                await teardown?.value
                return try CohereTranscriber(folder: folder)
            }
            pendingLoad = (bundle.modelName, task)
            return .loading(task)
        }
        let load: Task<CohereTranscriber, Error>
        switch source {
        case .ready(let transcriber): return transcriber
        case .loading(let task): load = task
        }

        let transcriber: CohereTranscriber
        do {
            transcriber = try await load.value
        } catch {
            lock.withLock { if pendingLoad?.task == load { pendingLoad = nil } }
            throw error
        }

        let (winner, isNew): (CohereTranscriber, Bool) = lock.withLock {
            if pendingLoad?.task == load { pendingLoad = nil }
            if let loaded, loaded.modelName == bundle.modelName {
                activeCount += 1
                return (loaded.transcriber, false)
            }
            // A different model only replaces an idle one; otherwise both stay until it is released.
            if activeCount == 0, let replaced = loaded?.transcriber { tearDown(replaced) }
            loaded = Loaded(modelName: bundle.modelName, transcriber: transcriber)
            activeCount += 1
            return (transcriber, true)
        }
        if isNew {
            logger.notice(
                "\(bundle.modelName, privacy: .public) loaded on GPU in \(startedAt.duration(to: .now).formatted(.units(allowed: [.milliseconds], width: .narrow)), privacy: .public)"
            )
        }
        return winner
    }

    private func release() {
        lock.withLock { activeCount = max(0, activeCount - 1) }
    }
}

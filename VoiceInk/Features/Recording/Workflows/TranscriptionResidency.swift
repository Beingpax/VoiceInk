import Foundation

/// Defers the global release of shared transcription resources (the Whisper context, `serviceRegistry.cleanup()`
/// with its VAD cache cleanup, transcribe.cpp, enhancement captured contexts and the VoiceInk Refine model)
/// until no dictation owns them.
///
/// Each dictation acquires ownership at capture start; the global release runs only when the last owner releases.
/// Per-recording VAD leases stay with each preparation; the VAD cache keeps its manager while any lease remains.
/// Idle unloading is separate: the residency holds no idle-unload lease, so it never keeps models alive against it.
@MainActor
final class TranscriptionResidency {
    private let releaseResources: @MainActor () async -> Void
    private var owners: Set<UUID> = []
    private var comparisons: [UUID: Task<Void, Never>] = [:]
    private var trial: Task<String, Error>?
    private var retained: [UUID: @MainActor () -> Void] = [:]
    private(set) var isClosed = false
    private var isReleasing = false
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    init(releaseResources: @escaping @MainActor () async -> Void) {
        self.releaseResources = releaseResources
    }

    var isOwned: Bool { !owners.isEmpty }
    var ownerCount: Int { owners.count }

    enum TrialError: LocalizedError {
        case busy
        var errorDescription: String? { String(localized: "Wait for dictation to finish and try again.") }
    }

    // A recording can arrive while a comparison is scoring, with no inference task to cancel.
    func startComparison(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        let task = Task { @MainActor in
            defer { comparisons[id] = nil }
            await operation()
        }
        comparisons[id] = task
        if isClosed { task.cancel() }
        return task
    }

    /// Quitting: cancels comparisons and retries and admits no more, so none can load a model again.
    func close() {
        isClosed = true
        cancelRetainedWork()
        retained.values.forEach { $0() }
    }

    /// Their last release frees the shared resources, so quitting waits for it.
    func waitForClosedWork() async {
        for task in comparisons.values { await task.value }
        if let trial { _ = await trial.result }
        while !owners.isEmpty, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        // Also frees what an import or retranscription loaded.
        await release([])
    }

    private func cancelRetainedWork() {
        comparisons.values.forEach { $0.cancel() }
        trial?.cancel()
    }

    func transcribeRetained(_ operation: @escaping @MainActor () async throws -> String) async throws -> String {
        guard !isClosed, owners.isEmpty, trial == nil else { throw TrialError.busy }
        return try await withRetainedAudio { [self] in
            guard !isClosed, owners.count == 1 else { throw TrialError.busy }
            let task = Task { @MainActor in
                try Task.checkCancellation()
                do {
                    let result = try await operation()
                    try Task.checkCancellation()
                    return result
                } catch {
                    try Task.checkCancellation()
                    throw error
                }
            }
            trial = task
            defer { trial = nil }
            return try await withTaskCancellationHandler {
                try await task.value
            } onCancel: { task.cancel() }
        }
    }

    func waitForRecordingPreparation() async throws {
        if let trial { _ = await trial.result }
        await waitForPendingRelease()
        try Task.checkCancellation()
        guard !isClosed else { throw CancellationError() }
    }

    func withRetainedAudio<Value: Sendable>(
        _ operation: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let owner = UUID()
        owners.insert(owner)
        await waitForPendingRelease()
        do {
            try Task.checkCancellation()
            guard !isClosed else { throw CancellationError() }
            let task = Task { @MainActor in try await operation() }
            retained[owner] = { task.cancel() }
            defer { retained[owner] = nil }
            let result = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            await release([owner])
            return result
        } catch {
            await release([owner])
            throw error
        }
    }

    func acquire(_ owner: UUID) {
        cancelRetainedWork()
        owners.insert(owner)
    }

    /// Drops an owner whose resources a newer dictation takes over, without releasing them.
    func relinquish(_ owner: UUID) {
        owners.remove(owner)
    }

    /// Releases the shared resources once no owner remains, including when none was ever acquired.
    func release(_ releasing: [UUID]) async {
        owners.subtract(releasing)
        await waitForPendingRelease()
        guard owners.isEmpty else { return }
        isReleasing = true
        await releaseResources()
        isReleasing = false
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    /// New owners wait here before loading, so a release in progress cannot free what they load.
    func waitForPendingRelease() async {
        while isReleasing {
            await withCheckedContinuation { releaseWaiters.append($0) }
        }
    }
}

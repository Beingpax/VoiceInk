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
        return task
    }

    func transcribeRetained(_ operation: @escaping @MainActor () async throws -> String) async throws -> String {
        guard owners.isEmpty, trial == nil else { throw TrialError.busy }
        return try await withRetainedAudio {
            guard owners.count == 1 else { throw TrialError.busy }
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
    }

    func withRetainedAudio<Value>(_ operation: @MainActor () async throws -> Value) async throws -> Value {
        let owner = UUID()
        owners.insert(owner)
        await waitForPendingRelease()
        do {
            try Task.checkCancellation()
            let result = try await operation()
            await release([owner])
            return result
        } catch {
            await release([owner])
            throw error
        }
    }

    func acquire(_ owner: UUID) {
        comparisons.values.forEach { $0.cancel() }
        trial?.cancel()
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

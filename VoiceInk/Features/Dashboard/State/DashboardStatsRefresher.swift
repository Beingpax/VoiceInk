import Foundation
import os
import SwiftData

/// Runs Insights stats loads in the background, one at a time.
/// A request during a load queues one more pass that only reads new sessions. Not observed by SwiftUI;
/// the UI updates once per finished load through `onResult`.
@MainActor
final class DashboardStatsRefresher {
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "DashboardStatsRefresher")

    private var debounceTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var needsAnotherPass = false
    /// Set by `stop()` to drop late results.
    private var isStopped = false

    nonisolated init() {}

    /// Asks for fresh stats. Does nothing if they are already current.
    /// - Parameter debounce: waits this long first, so back-to-back sessions share one load.
    func request(
        container: ModelContainer,
        debounce nanoseconds: UInt64 = 0,
        onResult: @escaping @MainActor (DashboardStatsSummary) -> Void
    ) {
        isStopped = false

        guard loadTask == nil else {
            needsAnotherPass = true
            return
        }

        debounceTask?.cancel()
        guard nanoseconds > 0 else {
            debounceTask = nil
            start(container: container, onResult: onResult)
            return
        }

        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            self?.debounceTask = nil
            self?.start(container: container, onResult: onResult)
        }
    }

    /// Cancels any waiting or running load and drops its result.
    func stop() {
        isStopped = true
        needsAnotherPass = false
        debounceTask?.cancel()
        debounceTask = nil
        loadTask?.cancel()
        loadTask = nil
    }

    private func start(container: ModelContainer, onResult: @escaping @MainActor (DashboardStatsSummary) -> Void) {
        guard loadTask == nil else {
            needsAnotherPass = true
            return
        }

        let cache = DashboardStatsCache.shared
        guard SessionMetricMigrationService.shared.isRunning || cache.shouldRefreshSnapshotAutomatically() else {
            return
        }

        let changeCountAtStart = cache.currentChangeCount()
        let previous = cache.currentAccumulator()

        loadTask = Task { [weak self] in
            let outcome: Result<(summary: DashboardStatsSummary, accumulator: DashboardStatsLoader.Accumulator), Error>
            do {
                outcome = .success(try await DashboardStatsLoader.load(from: container, reusing: previous))
            } catch {
                outcome = .failure(error)
            }
            self?.finish(outcome, changeCountAtStart: changeCountAtStart, container: container, onResult: onResult)
        }
    }

    private func finish(
        _ outcome: Result<(summary: DashboardStatsSummary, accumulator: DashboardStatsLoader.Accumulator), Error>,
        changeCountAtStart: Int,
        container: ModelContainer,
        onResult: @escaping @MainActor (DashboardStatsSummary) -> Void
    ) {
        loadTask = nil
        guard !isStopped else { return }

        switch outcome {
        case .success(let result):
            // Don't flash an empty dashboard while older sessions import.
            if result.summary.totalCount > 0 || !SessionMetricMigrationService.shared.isRunning {
                DashboardStatsCache.shared.update(
                    result.summary,
                    accumulator: result.accumulator,
                    changeCountAtLoadStart: changeCountAtStart
                )
                onResult(result.summary)
            }
        case .failure(let error):
            if !(error is CancellationError) {
                logger.error("Error loading dashboard stats: \(error, privacy: .public)")
            }
        }

        if needsAnotherPass {
            needsAnotherPass = false
            // Catch up on sessions that arrived during the load.
            start(container: container, onResult: onResult)
        }
    }
}

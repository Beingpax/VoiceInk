import Foundation

struct InsightModeCount: Equatable, Sendable {
    let name: String
    let count: Int
}

extension DashboardPeriodActivity {
    /// Modes ordered by session count, most used first, then by name.
    var rankedModes: [InsightModeCount] {
        modeSessionCounts
            .map { InsightModeCount(name: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                lhs.count == rhs.count
                    ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                    : lhs.count > rhs.count
            }
    }
}

/// How much of the transcribed audio stayed on this Mac.
struct InsightsLocalShare: Equatable, Sendable {
    /// Below this share the "On this Mac" tile isn't reassuring, so Insights shows another tile.
    static let minimumToShow = 0.8

    let fraction: Double
    let cloudAudio: TimeInterval
    let leadModelName: String
    let leadIsOnDevice: Bool

    init?(usage: ModelUsageSummary) {
        let models = usage.transcriptionModels
        let total = models.reduce(0) { $0 + $1.totalAudioDuration }
        guard total > 0, let lead = models.first else { return nil }

        let local = models
            .filter { ModelLocality.isOnDevice(transcriptionModelName: $0.name) }
            .reduce(0) { $0 + $1.totalAudioDuration }

        fraction = local / total
        cloudAudio = total - local
        leadModelName = lead.name
        leadIsOnDevice = ModelLocality.isOnDevice(transcriptionModelName: lead.name)
    }

    var isWorthShowing: Bool { fraction >= Self.minimumToShow }
}

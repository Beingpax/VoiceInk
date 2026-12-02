import Foundation

/// The words spoken in one mode over a period, and in how many dictations.
struct InsightModeWords: Equatable, Sendable {
    let name: String
    let words: Int
    let sessions: Int
}

extension DashboardPeriodActivity {
    /// Modes ordered by the words spoken in them, most first, then by name.
    var modesByWords: [InsightModeWords] {
        (modeWordCounts ?? [:])
            .filter { $0.value > 0 }
            .map { InsightModeWords(name: $0.key, words: $0.value, sessions: modeSessionCounts[$0.key] ?? 0) }
            .sorted { lhs, rhs in
                lhs.words == rhs.words
                    ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                    : lhs.words > rhs.words
            }
    }
}

/// How much of the transcribed audio stayed on this Mac.
struct InsightsLocalShare: Equatable, Sendable {
    /// Below this share the "On this Mac" tile isn't reassuring, so Insights shows another tile.
    static let minimumToShow = 0.8

    let fraction: Double
    /// Audio transcribed by models that run on this Mac.
    let localAudio: TimeInterval
    /// Audio sent to cloud transcription services.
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
        localAudio = local
        cloudAudio = total - local
        leadModelName = lead.name
        leadIsOnDevice = ModelLocality.isOnDevice(transcriptionModelName: lead.name)
    }

    var isWorthShowing: Bool { fraction >= Self.minimumToShow }
}

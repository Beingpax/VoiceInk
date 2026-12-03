import SwiftUI

// MARK: - Time saved

struct InsightsSavedTile: View {
    let saved: TimeInterval
    let words: Int

    var body: some View {
        DashboardHomeTile(style: .blue) {
            DashboardHomeTileLabel("Time saved", color: AppTheme.OnDark.textTertiary)

            DashboardHomeFigure(value: Formatters.formattedSavedTime(saved), size: 36, color: AppTheme.OnDark.text)
                .padding(.top, 10)

            Spacer(minLength: 8)

            Text("Typing \(Formatters.formattedCompactNumber(words)) words at \(Int(DashboardTimeSaving.averageTypingSpeedWordsPerMinute)) wpm, minus the time spent talking")
                .font(.system(size: 11.5))
                .foregroundStyle(AppTheme.OnDark.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Dictations

struct InsightsDictationsTile: View {
    let totals: DashboardMetricTotals

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Dictations")

            DashboardHomeFigure(value: Formatters.formattedNumber(totals.count), size: 36)
                .padding(.top, 10)

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 3) {
                DashboardLegendKey(color: AppTheme.Dashboard.blue, text: String(localized: "\(Formatters.formattedNumber(totals.words)) words"))
                DashboardLegendKey(color: AppTheme.Dashboard.limeDeep, text: String(localized: "\(InsightsFormat.audio(totals.duration)) of talking"))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - On this Mac

struct InsightsOnDeviceTile: View {
    let share: InsightsLocalShare?

    @State private var isDrawn = false

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("On this Mac")

            if let share {
                DashboardHomeFigure(value: InsightsFormat.percent(share.fraction), unit: String(localized: "of audio"))
                    .padding(.top, 10)

                Text("never left your device")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .padding(.top, 2)

                Spacer(minLength: 12)

                splitBar(share)

                // Each key matches its part of the bar, so the two figures read as the split.
                HStack(spacing: 6) {
                    DashboardLegendKey(color: AppTheme.Dashboard.blue, text: String(localized: "On device \(InsightsFormat.audio(share.localAudio))"), dotSize: 7)
                        .help(Text("Transcribed by models that run on this Mac"))
                    Spacer(minLength: 6)
                    if share.cloudAudio > 0 {
                        DashboardLegendKey(color: Self.cloudColor, text: String(localized: "Cloud \(InsightsFormat.audio(share.cloudAudio))"), dotSize: 7)
                            .help(Text("Sent to cloud transcription services"))
                    }
                }
                .padding(.top, 8)
            } else {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "No transcribed audio in this period.")
                Spacer(minLength: 0)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .accessibilityElement(children: .combine)
    }

    private static let cloudColor = AppTheme.Dashboard.slate.opacity(0.55)

    /// On-device audio in blue, cloud audio in grey, drawn in from the left.
    private func splitBar(_ share: InsightsLocalShare) -> some View {
        GeometryReader { proxy in
            let hasLocal = share.fraction > 0
            let hasCloud = share.fraction < 1
            let gap: CGFloat = hasLocal && hasCloud ? 2 : 0
            let localWidth = max((proxy.size.width - gap) * share.fraction, 9)

            ZStack(alignment: .leading) {
                Capsule().fill(AppTheme.Dashboard.groove)

                HStack(spacing: gap) {
                    if hasLocal {
                        Capsule()
                            .fill(LinearGradient.dashboardBar)
                            .frame(width: hasCloud ? localWidth : nil)
                    }
                    if hasCloud {
                        Capsule().fill(Self.cloudColor)
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().frame(width: proxy.size.width * (isDrawn ? 1 : 0))
                }
            }
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}

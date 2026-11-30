import SwiftUI

/// The four tiles under the summary, following the selected period.
struct InsightsTilesGrid: View {
    let activity: DashboardPeriodActivity
    let usage: ModelUsageSummary

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            InsightsModesTile(activity: activity)
            InsightsWaitTile(activity: activity)
            if let share = InsightsLocalShare(usage: usage) {
                InsightsOnDeviceTile(share: share)
            }
            if activity.sessionCount > 0 {
                InsightsPolishTile(activity: activity)
            }
        }
    }
}

/// Shared tile header: the feature's icon and name.
private struct InsightsTile<Content: View>: View {
    let icon: String
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            .labelStyle(.titleAndIcon)

            content()
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .dashboardInsightCardStyle(padding: 20, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

private struct InsightsTileValue: View {
    let value: String
    let caption: LocalizedStringKey
    var color: Color = AppTheme.Text.primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(value)
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.8)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.system(size: 12.5))
                .foregroundStyle(AppTheme.Text.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct InsightsTileKeys: View {
    let leading: String
    let trailing: String

    var body: some View {
        HStack {
            Text(leading)
            Spacer(minLength: 8)
            Text(trailing)
        }
        .font(.system(size: 11))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
    }
}

struct InsightsModesTile: View {
    let activity: DashboardPeriodActivity

    var body: some View {
        let modes = activity.rankedModes

        InsightsTile(icon: ViewType.modes.icon, title: "Modes") {
            if let top = modes.first {
                VStack(alignment: .leading, spacing: 2) {
                    Text(top.name)
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("leads with ^[\(top.count) session](inflect: true)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                InsightSplitBar(
                    segments: modes.enumerated().map { index, mode in
                        InsightSplitBarSegment(id: mode.name, value: Double(mode.count), color: InsightsPalette.modeColor(at: index))
                    },
                    height: 10
                )

                InsightsModeLegend(modes: modes)
            } else {
                Text("Use modes to see which one you rely on most.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
        }
    }
}

struct InsightsWaitTile: View {
    let activity: DashboardPeriodActivity

    var body: some View {
        InsightsTile(icon: "bolt.fill", title: "Typical wait") {
            if activity.timedTranscriptionCount > 0 {
                InsightsTileValue(value: InsightsFormat.latency(activity.averageWait), caption: "from stop to text")

                Spacer(minLength: 4)

                InsightSplitBar(
                    segments: [
                        InsightSplitBarSegment(id: "transcribe", value: activity.averageTranscriptionDuration, color: InsightsPalette.transcribeStep),
                        InsightSplitBarSegment(id: "enhance", value: activity.averageEnhancementShare, color: InsightsPalette.enhanceStep),
                    ],
                    height: 8
                )
                InsightsTileKeys(
                    leading: String(localized: "Transcribe \(InsightsFormat.latency(activity.averageTranscriptionDuration))"),
                    trailing: String(localized: "Enhance \(InsightsFormat.latency(activity.averageEnhancementShare))")
                )
            } else {
                Text("No timed dictations in this period.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
        }
    }
}

struct InsightsOnDeviceTile: View {
    let share: InsightsLocalShare

    var body: some View {
        InsightsTile(icon: ViewType.models.icon, title: "On this Mac") {
            InsightsTileValue(
                value: InsightsFormat.percent(share.fraction),
                caption: "of your audio never left your device"
            )

            Spacer(minLength: 4)

            InsightSplitBar(
                segments: [
                    InsightSplitBarSegment(id: "local", value: share.fraction, color: InsightsPalette.onDevice),
                    InsightSplitBarSegment(id: "cloud", value: 1 - share.fraction, color: AppTheme.Text.secondary.opacity(0.3)),
                ],
                height: 8
            )
            InsightsTileKeys(
                leading: String(localized: "On this Mac"),
                trailing: String(localized: "Cloud \(InsightsFormat.audio(share.cloudAudio))")
            )
        }
    }
}

struct InsightsPolishTile: View {
    let activity: DashboardPeriodActivity

    private var fraction: Double {
        activity.sessionCount > 0 ? Double(activity.enhancedSessionCount) / Double(activity.sessionCount) : 0
    }

    var body: some View {
        InsightsTile(icon: "sparkles", title: "AI enhancement") {
            InsightsTileValue(value: InsightsFormat.percent(fraction), caption: "of dictations enhanced by AI")

            Spacer(minLength: 4)

            InsightSplitBar(
                segments: [
                    InsightSplitBarSegment(id: "enhanced", value: Double(activity.enhancedSessionCount), color: InsightsPalette.enhanced),
                    InsightSplitBarSegment(
                        id: "raw",
                        value: Double(activity.sessionCount - activity.enhancedSessionCount),
                        color: AppTheme.Text.secondary.opacity(0.3)
                    ),
                ],
                height: 8
            )
            InsightsTileKeys(
                leading: String(localized: "\(activity.enhancedSessionCount) enhanced"),
                trailing: String(localized: "\(activity.sessionCount - activity.enhancedSessionCount) pasted as spoken")
            )
        }
    }
}

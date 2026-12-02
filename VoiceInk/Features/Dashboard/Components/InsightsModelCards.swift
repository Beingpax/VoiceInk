import SwiftUI

/// Shared by the two model cards that sit side by side, so their lists start at the same height.
enum InsightModelCardMetrics {
    static let visualHeight: CGFloat = 236
    static let ringSize: CGFloat = 196
}

// MARK: - AI Model Usage

struct ModelUsageCard: View {
    let usage: ModelUsageSummary
    let colors: InsightModelColors
    let onViewDetails: () -> Void

    private static func segmentID(_ kind: ModelInsightKind, _ name: String) -> String {
        "\(kind.rawValue):\(name)"
    }

    private var totalAudio: TimeInterval {
        usage.transcriptionModels.reduce(0) { $0 + $1.totalAudioDuration }
    }

    private var totalTokens: Int {
        usage.enhancementModels.reduce(0) { $0 + $1.estimatedTokens }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InsightCardHeader(
                title: "AI Model Usage",
                infoTip: ModelUsageText.estimateInfo,
                viewMoreHelp: String(localized: "Open detailed AI model usage"),
                onViewMore: onViewDetails
            )

            if usage.hasData {
                rings
                    .frame(width: InsightModelCardMetrics.ringSize, height: InsightModelCardMetrics.ringSize)
                    .frame(maxWidth: .infinity)
                    .frame(height: InsightModelCardMetrics.visualHeight)
                legends
            } else {
                InsightEmptyState(title: "No model usage", icon: ViewType.models.icon)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: .infinity, alignment: .top)
        .dashboardInsightCardStyle(padding: 20, alignment: .topLeading)
    }

    private var rings: some View {
        InsightDoubleRing(
            outer: usage.transcriptionModels.map {
                InsightRingSegment(
                    id: Self.segmentID(.transcription, $0.name),
                    value: $0.totalAudioDuration,
                    color: colors.color(for: $0.name, kind: .transcription)
                )
            },
            inner: usage.enhancementModels.map {
                InsightRingSegment(
                    id: Self.segmentID(.enhancement, $0.name),
                    value: Double($0.estimatedTokens),
                    color: colors.color(for: $0.name, kind: .enhancement)
                )
            }
        ) {
            VStack(spacing: 1) {
                Text("Audio")
                    .textCase(.uppercase)
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(AppTheme.Text.muted)
                Text(InsightsFormat.audio(totalAudio))
                    .font(.system(size: 20, weight: .semibold))
                    .tracking(-0.4)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.primary)
                if totalTokens > 0 {
                    Text("\(InsightsFormat.tokens(totalTokens)) tokens")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Share of audio and tokens by model")
    }

    private var legends: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !usage.transcriptionModels.isEmpty {
                InsightLegendSection(
                    title: "Transcription",
                    unit: "Audio",
                    rows: usage.transcriptionModels.map { model in
                        InsightLegendRow(
                            id: Self.segmentID(.transcription, model.name),
                            color: colors.color(for: model.name, kind: .transcription),
                            title: model.name,
                            detail: InsightsFormat.audio(model.totalAudioDuration),
                            value: totalAudio > 0 ? InsightsFormat.percent(model.totalAudioDuration / totalAudio) : "–"
                        )
                    }
                )
            }

            if !usage.transcriptionModels.isEmpty && !usage.enhancementModels.isEmpty {
                Divider()
            }

            if !usage.enhancementModels.isEmpty {
                InsightLegendSection(
                    title: "Enhancement",
                    unit: "Tokens",
                    rows: usage.enhancementModels.map { model in
                        InsightLegendRow(
                            id: Self.segmentID(.enhancement, model.name),
                            color: colors.color(for: model.name, kind: .enhancement),
                            title: model.name,
                            detail: InsightsFormat.tokens(model.estimatedTokens),
                            value: totalTokens > 0 ? InsightsFormat.percent(Double(model.estimatedTokens) / Double(totalTokens)) : "–"
                        )
                    }
                )
            }
        }
    }
}

// MARK: - AI Model Performance

struct ModelPerformanceCard: View {
    let performance: [ModelPerformanceSummary]
    let activity: DashboardPeriodActivity
    let colors: InsightModelColors
    let onViewDetails: () -> Void

    private var transcription: [ModelPerformanceSummary] {
        performance.filter { $0.kind == .transcription }.sortedForPerformanceDisplay()
    }

    private var enhancement: [ModelPerformanceSummary] {
        performance.filter { $0.kind == .enhancement }.sortedForPerformanceDisplay()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InsightCardHeader(
                title: "AI Model Performance",
                infoTip: ModelUsageText.performanceInfo,
                viewMoreHelp: String(localized: "Open detailed model performance"),
                onViewMore: onViewDetails
            )

            let waitHumps = InsightWaitHumps(activity: activity)
            if performance.isEmpty && waitHumps == nil {
                InsightEmptyState(title: "No model performance", icon: ViewType.models.icon)
            } else {
                Group {
                    if let waitHumps {
                        waitHumps
                    } else {
                        Text("No timed dictations in this period.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(height: InsightModelCardMetrics.visualHeight)

                if !performance.isEmpty {
                    legends
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: .infinity, alignment: .top)
        .dashboardInsightCardStyle(padding: 20, alignment: .topLeading)
    }

    private var legends: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !transcription.isEmpty {
                InsightLegendSection(
                    title: "Transcription",
                    unit: "Speed",
                    rows: transcription.map { model in
                        InsightLegendRow(
                            id: model.id,
                            color: colors.color(for: model.name, kind: .transcription),
                            title: model.name,
                            detail: InsightsFormat.latency(model.typicalDuration),
                            value: InsightsFormat.speed(model.averageSpeedFactor)
                        )
                    }
                )
            }

            if !transcription.isEmpty && !enhancement.isEmpty {
                Divider()
            }

            if !enhancement.isEmpty {
                InsightLegendSection(
                    title: "Enhancement",
                    unit: "Typical reply",
                    rows: enhancement.map { model in
                        InsightLegendRow(
                            id: model.id,
                            color: colors.color(for: model.name, kind: .enhancement),
                            title: model.name,
                            value: InsightsFormat.latency(model.typicalDuration)
                        )
                    }
                )
            }
        }
    }
}

import SwiftUI

// MARK: - AI Model Usage · Share Rings

struct ShareRingsCard: View {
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
                headline
                    .font(.system(size: 20, weight: .semibold))
                    .tracking(-0.3)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 24) {
                        rings.frame(width: 190, height: 190)
                        legends.frame(minWidth: 280)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        rings.frame(width: 190, height: 190).frame(maxWidth: .infinity)
                        legends
                    }
                }
            } else {
                InsightEmptyState(title: "No model usage", icon: ViewType.models.icon)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .dashboardInsightCardStyle(padding: 20, alignment: .topLeading)
    }

    /// One line each for transcription and enhancement.
    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lead = usage.transcriptionModels.first, totalAudio > 0 {
                let color = colors.color(for: lead.name, kind: .transcription)
                let share = InsightsFormat.percent(lead.totalAudioDuration / totalAudio)
                Text("\(Text(lead.name).foregroundStyle(color)) transcribed \(Text(share).foregroundStyle(color)) of your audio.")
            }
            if let lead = usage.enhancementModels.first, totalTokens > 0 {
                let color = colors.color(for: lead.name, kind: .enhancement)
                let share = InsightsFormat.percent(Double(lead.estimatedTokens) / Double(totalTokens))
                Text("\(Text(lead.name).foregroundStyle(color)) enhanced \(Text(share).foregroundStyle(color)) of your text.")
            }
        }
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
            ringCenter
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Share of audio and tokens by model")
    }

    private var ringCenter: some View {
        VStack(spacing: 1) {
            InsightRingCenterLabel(title: "Audio")
            Text(InsightsFormat.audio(totalAudio))
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.4)
                .monospacedDigit()
            if totalTokens > 0 {
                Text("\(InsightsFormat.tokens(totalTokens)) tokens")
                    .font(.system(size: 10.5))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
        }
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

// MARK: - AI Model Performance · Speed Rings

struct SpeedRingsCard: View {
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

    private var fastestEnhancement: ModelPerformanceSummary? {
        enhancement
            .filter { ($0.typicalDuration ?? 0) > 0 }
            .min { ($0.typicalDuration ?? .infinity) < ($1.typicalDuration ?? .infinity) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InsightCardHeader(
                title: "AI Model Performance",
                infoTip: ModelUsageText.performanceInfo,
                viewMoreHelp: String(localized: "Open detailed model performance"),
                onViewMore: onViewDetails
            )

            if performance.isEmpty {
                InsightEmptyState(title: "No model performance", icon: ViewType.models.icon)
            } else {
                headline
                    .font(.system(size: 20, weight: .semibold))
                    .tracking(-0.3)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 24) {
                        dial.frame(width: 190, height: 190)
                        legends.frame(minWidth: 280)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        dial.frame(width: 190, height: 190).frame(maxWidth: .infinity)
                        legends
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .dashboardInsightCardStyle(padding: 20, alignment: .topLeading)
    }

    /// One line each for transcription and enhancement.
    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lead = transcription.first, let speed = lead.averageSpeedFactor {
                let color = colors.color(for: lead.name, kind: .transcription)
                let factor = InsightsFormat.speed(speed)
                Text("\(Text(lead.name).foregroundStyle(color)) transcribes \(Text(factor).foregroundStyle(color)) faster than real time.")
            }
            if let fastest = fastestEnhancement {
                let color = colors.color(for: fastest.name, kind: .enhancement)
                let time = InsightsFormat.latency(fastest.typicalDuration)
                Text("\(Text(fastest.name).foregroundStyle(color)) enhances in \(Text(time).foregroundStyle(color)).")
            }
        }
    }

    private var dial: some View {
        let lead = transcription.first
        let mainEnhancement = enhancement.first
        let leadColor = lead.map { colors.color(for: $0.name, kind: .transcription) } ?? InsightsPalette.transcription[0]
        let enhancementColor = mainEnhancement.map { colors.color(for: $0.name, kind: .enhancement) }
            ?? InsightsPalette.enhancement[0]
        let hole = mainEnhancement == nil ? InsightRingMetrics.soloDialHole : InsightRingMetrics.dialHole

        return ZStack {
            InsightDialTrack(
                fill: InsightDialScale.transcription(lead?.averageSpeedFactor ?? 0),
                colors: [leadColor.opacity(0.35), leadColor],
                markers: transcription.dropFirst().compactMap { model in
                    model.averageSpeedFactor.map {
                        InsightDialMarker(
                            id: model.id,
                            position: InsightDialScale.transcription($0),
                            color: colors.color(for: model.name, kind: .transcription)
                        )
                    }
                },
                innerRadius: InsightRingMetrics.dialOuterBand.lowerBound,
                outerRadius: InsightRingMetrics.dialOuterBand.upperBound
            )

            if mainEnhancement != nil {
                InsightDialTrack(
                    fill: InsightDialScale.enhancement(mainEnhancement?.typicalDuration ?? 0),
                    colors: [enhancementColor.opacity(0.35), enhancementColor],
                    markers: enhancement.dropFirst().compactMap { model in
                        model.typicalDuration.map {
                            InsightDialMarker(
                                id: model.id,
                                position: InsightDialScale.enhancement($0),
                                color: colors.color(for: model.name, kind: .enhancement)
                            )
                        }
                    },
                    innerRadius: InsightRingMetrics.dialInnerBand.lowerBound,
                    outerRadius: InsightRingMetrics.dialInnerBand.upperBound,
                    markerSize: 8,
                    revealDelay: InsightRingMetrics.innerRevealDelay
                )
            }

            InsightRingHole(innerRadius: hole) {
                VStack(spacing: 1) {
                    InsightRingCenterLabel(title: "typical wait")
                    Text(activity.timedTranscriptionCount > 0 ? InsightsFormat.latency(activity.averageWait) : "–")
                        .font(.system(size: 22, weight: .semibold))
                        .tracking(-0.4)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
        }
        .overlay(alignment: .bottom) {
            HStack {
                Text("slower")
                Spacer()
                Text("faster")
            }
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            // Sits just under each end of the dial.
            .padding(.horizontal, 20)
            .offset(y: -12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed of your models and your typical wait")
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
                            detail: model.slowProcessingDuration.map { String(localized: "slow \(InsightsFormat.latency($0))") } ?? "",
                            value: InsightsFormat.latency(model.typicalDuration)
                        )
                    }
                )
            }
        }
    }
}

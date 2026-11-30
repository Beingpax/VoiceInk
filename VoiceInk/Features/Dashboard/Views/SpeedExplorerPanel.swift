import SwiftUI

/// AI Model Performance details, laid out like AI Model Usage.
struct SpeedExplorerPanel: View {
    let performance: [ModelPerformanceSummary]
    /// Same-period usage, for "Used most for" and "Paired with".
    let usage: ModelUsageSummary
    let colors: InsightModelColors
    let onClose: () -> Void

    var body: some View {
        QuickPanelScaffold {
            Group {
                if performance.isEmpty {
                    ModelInsightPanelEmptyState(title: "No model performance for this period")
                } else {
                    ScrollView {
                        SpeedExplorerContent(performance: performance, usage: usage, colors: colors)
                            .padding(.horizontal, 18)
                            .padding(.top, 76)
                            .padding(.bottom, 24)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } header: {
            ModelInsightPanelHeader(title: "AI Model Performance", onClose: onClose)
        }
        .background(AppTheme.Insights.page)
    }
}

private struct SpeedExplorerContent: View {
    let performance: [ModelPerformanceSummary]
    let usage: ModelUsageSummary
    let colors: InsightModelColors

    @State private var selectedID: String?

    /// Fastest first.
    private func models(_ kind: ModelInsightKind) -> [ModelPerformanceSummary] {
        performance
            .filter { $0.kind == kind && ($0.typicalDuration ?? 0) > 0 }
            .sorted { ($0.typicalDuration ?? .infinity) < ($1.typicalDuration ?? .infinity) }
    }

    private func selected(transcription: [ModelPerformanceSummary], enhancement: [ModelPerformanceSummary]) -> ModelPerformanceSummary? {
        if let selectedID, let match = (transcription + enhancement).first(where: { $0.id == selectedID }) {
            return match
        }
        // Default to the most used model.
        return mostUsed(transcription) ?? mostUsed(enhancement)
    }

    private func mostUsed(_ models: [ModelPerformanceSummary]) -> ModelPerformanceSummary? {
        models.max { $0.sessionCount < $1.sessionCount }
    }

    /// Selects a paired model, if it has timings to show here.
    private func select(kind: ModelInsightKind, name: String, among models: [ModelPerformanceSummary]) {
        if let match = models.first(where: { $0.kind == kind && $0.name == name }) {
            selectedID = match.id
        }
    }

    var body: some View {
        let transcription = models(.transcription)
        let enhancement = models(.enhancement)
        let selected = selected(transcription: transcription, enhancement: enhancement)

        VStack(alignment: .leading, spacing: 18) {
            dial(transcription: transcription, enhancement: enhancement, selected: selected)
                .frame(width: 240, height: 240)
                .frame(maxWidth: .infinity)

            if let selected {
                let color = colors.color(for: selected.name, kind: selected.kind)
                InsightModelProfileCard(name: selected.name, kind: selected.kind, color: color, facts: facts(for: selected)) {
                    InsightModelUsageExtras(usage: usage, kind: selected.kind, name: selected.name, color: color) { kind, name in
                        select(kind: kind, name: name, among: transcription + enhancement)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("All models")
                    .font(.system(size: 13, weight: .semibold))

                if !transcription.isEmpty {
                    section("Transcription", models: transcription, selectedID: selected?.id)
                }

                if !enhancement.isEmpty {
                    section("Enhancement", models: enhancement, selectedID: selected?.id)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.Insights.card))
        }
    }

    // MARK: Dial

    /// Transcription outside, enhancement inside, one dot per model; further round is faster.
    /// The other track stays filled to its most used model, faded.
    private func dial(
        transcription: [ModelPerformanceSummary],
        enhancement: [ModelPerformanceSummary],
        selected: ModelPerformanceSummary?
    ) -> some View {
        let hasEnhancement = !enhancement.isEmpty
        let hole = hasEnhancement ? InsightRingMetrics.dialHole : InsightRingMetrics.soloDialHole

        return ZStack {
            track(transcription, selected: selected, band: InsightRingMetrics.dialOuterBand, markerSize: 10)

            if hasEnhancement {
                track(
                    enhancement,
                    selected: selected,
                    band: InsightRingMetrics.dialInnerBand,
                    markerSize: 9,
                    revealDelay: InsightRingMetrics.innerRevealDelay
                )
            }

            InsightRingHole(innerRadius: hole) {
                if let selected {
                    VStack(spacing: 3) {
                        Text(selected.name)
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .truncationMode(.tail)
                        Text(InsightsFormat.latency(selected.typicalDuration))
                            .font(.system(size: 30, weight: .heavy))
                            .tracking(-1)
                            .monospacedDigit()
                            .foregroundStyle(colors.color(for: selected.name, kind: selected.kind))
                        Text("median")
                            .font(.system(size: 9.5))
                            .foregroundStyle(AppTheme.Text.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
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
            .padding(.horizontal, 28)
            .offset(y: -18)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Median time of each model. Select a model below to see its details.")
    }

    private func track(
        _ models: [ModelPerformanceSummary],
        selected: ModelPerformanceSummary?,
        band: ClosedRange<CGFloat>,
        markerSize: CGFloat,
        revealDelay: Double = 0
    ) -> some View {
        let selectedHere = models.first { $0.id == selected?.id }
        let shown = selectedHere ?? mostUsed(models)
        let fillColor = shown.map { colors.color(for: $0.name, kind: $0.kind) } ?? .clear

        return InsightDialTrack(
            fill: shown.map { SpeedDialScale.position($0) } ?? 0,
            colors: [fillColor.opacity(0.35), fillColor],
            markers: models.map { model in
                InsightDialMarker(
                    id: model.id,
                    position: SpeedDialScale.position(model),
                    color: colors.color(for: model.name, kind: model.kind)
                )
            },
            innerRadius: band.lowerBound,
            outerRadius: band.upperBound,
            selectedMarkerID: selectedHere?.id,
            markerSize: markerSize,
            isDimmed: selected != nil && selectedHere == nil,
            revealDelay: revealDelay,
            onSelect: { selectedID = $0 }
        )
    }

    // MARK: List

    private func section(_ title: LocalizedStringKey, models: [ModelPerformanceSummary], selectedID: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text("Median time")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)

            VStack(spacing: 6) {
                ForEach(models) { model in
                    row(model, isSelected: model.id == selectedID)
                }
            }
        }
    }

    private func row(_ model: ModelPerformanceSummary, isSelected: Bool) -> some View {
        let color = colors.color(for: model.name, kind: model.kind)

        return Button {
            selectedID = model.id
        } label: {
            HStack(spacing: 10) {
                InsightSwatch(color: color)
                Text(model.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(InsightsFormat.latency(model.typicalDuration))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AppTheme.Insights.elevated))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(color, lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Facts

    /// Fast and slow are the 10th and 90th percentiles: 8 in 10 sessions fall between them.
    private func facts(for model: ModelPerformanceSummary) -> [InsightProfileFact] {
        [
            InsightProfileFact(value: InsightsFormat.latency(model.typicalDuration), label: String(localized: "median")),
            InsightProfileFact(
                value: InsightsFormat.latency(model.fastProcessingDuration),
                label: String(localized: "fast"),
                help: String(localized: "1 in 10 sessions were faster than this")
            ),
            InsightProfileFact(
                value: InsightsFormat.latency(model.slowProcessingDuration),
                label: String(localized: "slow"),
                help: String(localized: "1 in 10 sessions were slower than this")
            ),
            InsightProfileFact(value: Formatters.formattedNumber(model.sessionCount), label: String(localized: "sessions")),
        ]
    }
}

/// Places a median time on a log scale from 8 s (empty) to 0.1 s (full).
private enum SpeedDialScale {
    private static let slowest: TimeInterval = 8
    private static let fastest: TimeInterval = 0.1

    static func position(_ model: ModelPerformanceSummary) -> Double {
        let seconds = max(model.typicalDuration ?? slowest, 0.001)
        let fraction = 1 - (log(seconds) - log(fastest)) / (log(slowest) - log(fastest))
        return min(max(fraction, 0), 1)
    }
}

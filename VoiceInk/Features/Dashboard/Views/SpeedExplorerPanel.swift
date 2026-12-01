import SwiftUI

/// AI Model Performance details: the selected model's profile above a list of every model.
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
        .background(AppTheme.Surface.window)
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

        VStack(alignment: .leading, spacing: 12) {
            if let selected {
                let color = colors.color(for: selected.name, kind: selected.kind)
                InsightModelProfileCard(name: selected.name, kind: selected.kind, facts: facts(for: selected)) {
                    InsightModelUsageExtras(usage: usage, kind: selected.kind, name: selected.name, color: color) { kind, name in
                        select(kind: kind, name: name, among: transcription + enhancement)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                DashboardHomeTileLabel("All models")

                if !transcription.isEmpty {
                    section("Transcription", models: transcription, selectedID: selected?.id)
                }

                if !enhancement.isEmpty {
                    section("Enhancement", models: enhancement, selectedID: selected?.id)
                }
            }
            .padding(16)
            .background(AppGroupedCardBackground(cornerRadius: AppTheme.Dashboard.tileRadius))
        }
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
            InsightModelRow(name: model.name, color: color, isSelected: isSelected) {
                Text(InsightsFormat.latency(model.typicalDuration))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .frame(minWidth: 52, alignment: .trailing)
            }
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

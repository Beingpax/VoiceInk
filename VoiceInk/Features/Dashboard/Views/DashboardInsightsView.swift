import SwiftUI

struct DashboardInsightsView: View {
    @Binding var selectedPeriod: DashboardInsightPeriod
    let summary: DashboardStatsSummary
    let onBack: () -> Void
    let onViewModelUsage: () -> Void
    let onViewModelPerformance: () -> Void

    private var modelUsage: ModelUsageSummary {
        summary.modelUsage(for: selectedPeriod)
    }

    private var modelPerformance: [ModelPerformanceSummary] {
        summary.modelPerformance(for: selectedPeriod)
    }

    private var periodActivity: DashboardPeriodActivity {
        summary.activity(for: selectedPeriod)
    }

    var body: some View {
        let colors = InsightModelColors(usage: modelUsage, performance: modelPerformance)

        VStack(alignment: .leading, spacing: 20) {
            header

            InsightsSummaryCard(
                summary: summary,
                period: selectedPeriod,
                colors: colors,
                onOpenModelPerformance: onViewModelPerformance
            )

            InsightsTilesGrid(activity: periodActivity, usage: modelUsage)

            // Hidden until there are sessions with a known app in this period.
            if let apps = InsightsAppsModel(summary: summary, period: selectedPeriod) {
                InsightsAppsCard(model: apps)
            }

            ShareRingsCard(
                usage: modelUsage,
                colors: colors,
                onViewDetails: onViewModelUsage
            )

            SpeedRingsCard(
                performance: modelPerformance,
                activity: periodActivity,
                colors: colors,
                onViewDetails: onViewModelPerformance
            )
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(DashboardInsightButtonStyle())
            .help("Back to dashboard")
            .accessibilityLabel("Back to dashboard")

            Text("Insights")
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 16)

            // Chosen by header width only, so changing the period never flips it.
            ViewThatFits(in: .horizontal) {
                InsightsPeriodSwitcher(selection: $selectedPeriod, style: .segmented)
                InsightsPeriodSwitcher(selection: $selectedPeriod, style: .compact)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

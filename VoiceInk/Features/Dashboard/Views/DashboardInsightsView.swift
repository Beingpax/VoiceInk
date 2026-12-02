import SwiftUI

/// Insights: Home's layout for any period. "Since you started" always covers all time.
struct DashboardInsightsView: View {
    @Binding var selectedPeriod: DashboardInsightPeriod
    let summary: DashboardStatsSummary
    let width: CGFloat
    let onBack: () -> Void
    let onViewModelUsage: () -> Void
    let onViewModelPerformance: () -> Void

    private static let gap = DashboardHomeGrid.gap

    private var column: CGFloat { max((width - Self.gap * 3) / 4, 0) }
    private var double: CGFloat { column * 2 + Self.gap }
    private var triple: CGFloat { column * 3 + Self.gap * 2 }
    private var third: CGFloat { max((width - Self.gap * 2) / 3, 0) }

    private var modelUsage: ModelUsageSummary {
        summary.modelUsage(for: selectedPeriod)
    }

    private var modelPerformance: [ModelPerformanceSummary] {
        summary.modelPerformance(for: selectedPeriod)
    }

    var body: some View {
        let model = InsightsPeriodModel(summary: summary, period: selectedPeriod)
        let colors = InsightModelColors(usage: modelUsage, performance: modelPerformance)

        VStack(alignment: .leading, spacing: 18) {
            header

            DashboardHomeStory(
                pieces: model.story,
                accessibilityText: model.storyText,
                fontSize: width > 900 ? 34 : 30
            )
            .padding(.bottom, 4)

            VStack(spacing: Self.gap) {
                HStack(alignment: .top, spacing: Self.gap) {
                    DashboardJourneyTile(journey: DashboardHomeDetails.journey(summary: summary))
                        .frame(width: triple)

                    VStack(spacing: Self.gap) {
                        InsightsSavedTile(saved: model.saved, words: model.totals.words)
                            .frame(minHeight: 140)
                        InsightsDictationsTile(totals: model.totals)
                            .frame(minHeight: 140)
                    }
                    .frame(width: column)
                }
                .fixedSize(horizontal: false, vertical: true)

                row(minHeight: 184) {
                    DashboardModesTile(modes: model.modes)
                        .frame(width: double)
                    DashboardAppsTile(apps: model.apps)
                        .frame(width: double)
                }

                row(minHeight: 196) {
                    DashboardPagesTile(words: model.totals.words)
                        .frame(width: double)
                    DashboardWaitTile(wait: model.wait)
                        .frame(width: double)
                }

                // Three small tiles. Reliability stands in when "On this Mac" isn't worth showing.
                row(minHeight: 184) {
                    DashboardEnhancementTile(enhanced: model.enhancedSessions, sessions: model.sessions)
                        .frame(width: third)
                    if let share = model.localShare, share.isWorthShowing {
                        InsightsOnDeviceTile(share: share)
                            .frame(width: third)
                    } else {
                        DashboardReliabilityTile(reliability: model.reliability, emptyText: "Nothing recorded in this period.")
                            .frame(width: third)
                    }
                    DashboardDaypartsTile(dayparts: model.dayparts)
                        .frame(width: third)
                }

                row(minHeight: 0) {
                    ModelUsageCard(
                        usage: modelUsage,
                        colors: colors,
                        onViewDetails: onViewModelUsage
                    )
                    .frame(width: double)

                    ModelPerformanceCard(
                        performance: modelPerformance,
                        activity: summary.activity(for: selectedPeriod),
                        colors: colors,
                        onViewDetails: onViewModelPerformance
                    )
                    .frame(width: double)
                }
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    /// Tiles side by side, all as tall as the tallest and at least `minHeight`.
    private func row<Content: View>(minHeight: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: Self.gap) {
            content()
        }
        .environment(\.dashboardTileMinHeight, minHeight)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(DashboardInsightButtonStyle())
            .help("Back to dashboard")
            .accessibilityLabel("Back to dashboard")

            Text("Insights")
                .font(.system(size: 23, weight: .bold))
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

import SwiftUI

/// The home bento: four columns that follow the story above it. The week's words lead, then
/// where and when they went, how you dictate, and last what VoiceInk did for you.
struct DashboardHomeGrid: View {
    let model: DashboardHomeModel
    let details: DashboardHomeDetails
    let width: CGFloat
    let canViewInsights: Bool
    let onViewInsights: () -> Void

    static let gap: CGFloat = 12

    private var column: CGFloat { max((width - Self.gap * 3) / 4, 0) }
    private var double: CGFloat { column * 2 + Self.gap }
    private var triple: CGFloat { column * 3 + Self.gap * 2 }

    var body: some View {
        VStack(spacing: Self.gap) {
            HStack(alignment: .top, spacing: Self.gap) {
                DashboardWeekChartTile(days: model.days)
                    .frame(width: triple)
                    .frame(minHeight: 340)

                VStack(spacing: Self.gap) {
                    DashboardStreakTile(days: model.streakDays, week: model.streakWeek)
                        .frame(minHeight: 168)
                    DashboardTodayTile(words: model.todayWords, typicalDay: details.typicalDay)
                        .frame(minHeight: 168)
                }
                .frame(width: column)
            }
            .fixedSize(horizontal: false, vertical: true)

            row(minHeight: 196) {
                DashboardPagesTile(words: details.words)
                    .frame(width: column)
                DashboardAppsTile(apps: model.apps)
                    .frame(width: double)
                DashboardDaypartsTile(dayparts: details.dayparts)
                    .frame(width: column)
            }

            row(minHeight: 196) {
                DashboardModeLengthTile(lengths: details.modeLengths)
                    .frame(width: double)
                DashboardEnhancementTile(enhanced: details.enhancedSessions, sessions: details.sessions)
                    .frame(width: double)
            }

            row(minHeight: 196) {
                DashboardWaitTile(wait: model.wait)
                    .frame(width: column)
                DashboardReliabilityTile(reliability: details.reliability)
                    .frame(width: column)
                DashboardSavedTile(
                    allTimeSaved: model.allTimeSaved,
                    weekSaved: model.weekSaved,
                    totalWords: model.totalWords,
                    canViewInsights: canViewInsights,
                    onViewInsights: onViewInsights
                )
                .frame(width: double)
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
}

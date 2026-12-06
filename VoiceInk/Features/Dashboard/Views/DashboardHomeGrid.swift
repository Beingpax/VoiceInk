import SwiftUI

struct DashboardHomeGrid: View {
    let model: DashboardHomeModel
    let details: DashboardHomeDetails
    let width: CGFloat

    static let gap: CGFloat = 12
    static let topRowHeight: CGFloat = 196
    static let bottomRowHeight: CGFloat = 184

    /// Tile widths for a grid of a given width, shared with the skeleton.
    struct Metrics {
        let column: CGFloat
        let double: CGFloat
        let third: CGFloat

        init(width: CGFloat) {
            let gap = DashboardHomeGrid.gap
            column = max((width - gap * 3) / 4, 0)
            double = column * 2 + gap
            third = max((width - gap * 2) / 3, 0)
        }
    }

    // Two rows in Insights' order: Streak, Today, Modes, then Typical wait, On this Mac, Dayparts.
    var body: some View {
        let metrics = Metrics(width: width)

        VStack(spacing: Self.gap) {
            Self.row(minHeight: Self.topRowHeight) {
                DashboardStreakTile(days: model.streakDays, week: model.streakWeek)
                    .frame(width: metrics.column)
                DashboardTodayTile(words: model.todayWords, typicalDay: details.typicalDay)
                    .frame(width: metrics.column)
                DashboardModesTile(modes: details.modes)
                    .frame(width: metrics.double)
            }

            Self.row(minHeight: Self.bottomRowHeight) {
                DashboardWaitTile(wait: model.wait)
                    .frame(width: metrics.third)
                // Same rule as Insights: Reliability stands in when "On this Mac" isn't worth showing.
                if let share = details.localShare, share.isWorthShowing {
                    InsightsOnDeviceTile(share: share)
                        .frame(width: metrics.third)
                } else {
                    DashboardReliabilityTile(reliability: details.reliability)
                        .frame(width: metrics.third)
                }
                DashboardDaypartsTile(dayparts: details.dayparts)
                    .frame(width: metrics.third)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    static func row<Content: View>(minHeight: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: gap) {
            content()
        }
        .environment(\.dashboardTileMinHeight, minHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}

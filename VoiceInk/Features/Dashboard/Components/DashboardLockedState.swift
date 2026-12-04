import SwiftUI

/// Home before enough has been recorded: a faded outline of the stats to come.
struct DashboardLockedState: View {
    static let unlockDuration: TimeInterval = 30 * 60

    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let gap = DashboardHomeGrid.gap
    private let chartHeights: [CGFloat] = [0.45, 0.7, 0.35, 0.9, 0.6, 0.8, 0.5]
    private let appWidths: [CGFloat] = [110, 80, 60]

    var body: some View {
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                chartTile
                savedTile
            }
            .frame(height: 190)

            HStack(spacing: gap) {
                streakTile
                todayTile
                appsTile
            }
            .frame(height: 150)
        }
        .opacity(isPulsing ? 0.5 : 0.85)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }

    /// The Home story while locked, in place of the usual weekly summary.
    static func story(recordedDuration: TimeInterval) -> [DashboardHomeModel.StoryPiece] {
        let target = Int(unlockDuration / 60)
        let recorded = min(Int(recordedDuration / 60), target)
        let remaining = max(target - recorded, 1)
        let minutes = { (count: Int) in Formatters.formattedSavedTime(TimeInterval(count * 60)) }

        guard recordedDuration > 0 else {
            return DashboardHomeModel.pieces(
                String(localized: "Your stats come to life after %@ of recording. Start dictating anywhere.", comment: "Dashboard story before any recording. %@ is a duration such as '30m'."),
                [.time(minutes(target))]
            )
        }
        return DashboardHomeModel.pieces(
            String(localized: "You've recorded %1$@ so far. %2$@ more and your stats come to life.", comment: "Dashboard story while stats are locked. %1$@ is the time recorded, such as '12m'. %2$@ is the time left, such as '18m'."),
            [.time(minutes(recorded)), .highlight(minutes(remaining))]
        )
    }

    // MARK: - Ghost tiles

    private var chartTile: some View {
        DashboardHomeTile {
            ghost(width: 90, height: 9)
            Spacer(minLength: 12)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(chartHeights.indices, id: \.self) { index in
                    ghost(height: 110 * chartHeights[index])
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var savedTile: some View {
        DashboardHomeTile {
            ghost(width: 110, height: 9)
            ghost(width: 140, height: 34).padding(.top, 14)
            ghost(height: 8).padding(.top, 12)
            ghost(width: 120, height: 8).padding(.top, 6)
            Spacer(minLength: 10)
            ghost(width: 130, height: 30)
        }
    }

    private var streakTile: some View {
        DashboardHomeTile {
            ghost(width: 60, height: 9)
            ghost(width: 70, height: 26).padding(.top, 12)
            Spacer(minLength: 10)
            HStack(spacing: 5) {
                ForEach(0..<7, id: \.self) { _ in
                    ghost(height: 18).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var todayTile: some View {
        DashboardHomeTile {
            ghost(width: 70, height: 9)
            ghost(width: 100, height: 26).padding(.top, 12)
            Spacer(minLength: 10)
            ghost(height: 8)
            ghost(width: 90, height: 8).padding(.top, 6)
        }
    }

    private var appsTile: some View {
        DashboardHomeTile {
            ghost(width: 80, height: 9)
            Spacer(minLength: 10)
            ForEach(appWidths.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    Circle().fill(AppTheme.Dashboard.groove).frame(width: 18, height: 18)
                    ghost(width: appWidths[index], height: 8)
                }
                .padding(.top, index == 0 ? 0 : 7)
            }
        }
    }

    private func ghost(width: CGFloat? = nil, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: min(height / 2, 5), style: .continuous)
            .fill(AppTheme.Dashboard.groove)
            .frame(width: width, height: height)
    }
}

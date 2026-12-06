import SwiftUI

/// Home's tiles before there's enough to show: faded outlines in the same layout, gently pulsing.
struct DashboardHomeSkeleton: View {
    let width: CGFloat

    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let daypartHeights: [CGFloat] = [0.45, 0.85, 0.65, 0.3]

    var body: some View {
        let metrics = DashboardHomeGrid.Metrics(width: width)

        VStack(spacing: DashboardHomeGrid.gap) {
            DashboardHomeGrid.row(minHeight: DashboardHomeGrid.topRowHeight) {
                streakTile.frame(width: metrics.column)
                todayTile.frame(width: metrics.column)
                modesTile.frame(width: metrics.double)
            }

            DashboardHomeGrid.row(minHeight: DashboardHomeGrid.bottomRowHeight) {
                waitTile.frame(width: metrics.third)
                onDeviceTile.frame(width: metrics.third)
                daypartsTile.frame(width: metrics.third)
            }
        }
        .frame(width: width, alignment: .topLeading)
        .opacity(isPulsing ? 0.5 : 0.85)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }

    // MARK: - Ghost tiles

    private var streakTile: some View {
        DashboardHomeTile {
            ghost(width: 56, height: 10)
            ghost(width: 64, height: 32).padding(.top, 14)
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { _ in
                    ghost(height: 22).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var todayTile: some View {
        DashboardHomeTile {
            ghost(width: 50, height: 10)
            ghost(width: 110, height: 32).padding(.top, 14)
            Spacer(minLength: 12)
            ghost(height: 8)
            ghost(width: 90, height: 8).padding(.top, 6)
        }
    }

    private var modesTile: some View {
        DashboardHomeTile {
            HStack {
                ghost(width: 60, height: 10)
                Spacer(minLength: 0)
                ghost(width: 70, height: 10)
            }
            ghost(width: 260, height: 18).padding(.top, 12)
            ghost(height: 24).padding(.top, 14)
            HStack(spacing: 24) {
                legendGhost(width: 110)
                legendGhost(width: 90)
            }
            .padding(.top, 14)
            legendGhost(width: 70).padding(.top, 8)
            Spacer(minLength: 12)
            ghost(width: 240, height: 8)
        }
    }

    private var waitTile: some View {
        DashboardHomeTile {
            ghost(width: 90, height: 10)
            ghost(width: 100, height: 32).padding(.top, 14)
            Spacer(minLength: 12)
            ghost(height: 8)
            ghost(width: 110, height: 7).padding(.top, 8)
            ghost(width: 100, height: 7).padding(.top, 5)
        }
    }

    private var onDeviceTile: some View {
        DashboardHomeTile {
            ghost(width: 90, height: 10)
            ghost(width: 130, height: 32).padding(.top, 14)
            ghost(width: 150, height: 8).padding(.top, 8)
            Spacer(minLength: 12)
            ghost(height: 8)
            ghost(width: 120, height: 7).padding(.top, 8)
        }
    }

    private var daypartsTile: some View {
        DashboardHomeTile {
            ghost(width: 80, height: 10)
            Spacer(minLength: 12)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(daypartHeights.indices, id: \.self) { index in
                    ghost(height: 104 * daypartHeights[index])
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 104, alignment: .bottom)
        }
    }

    private func legendGhost(width: CGFloat) -> some View {
        HStack(spacing: 8) {
            Circle().fill(AppTheme.Dashboard.groove).frame(width: 8, height: 8)
            ghost(width: width, height: 8)
        }
    }

    private func ghost(width: CGFloat? = nil, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: min(height / 2, 5), style: .continuous)
            .fill(AppTheme.Dashboard.groove)
            .frame(width: width, height: height)
    }
}

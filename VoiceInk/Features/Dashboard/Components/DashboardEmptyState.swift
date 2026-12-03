import SwiftUI

struct DashboardEmptyState: View {
    private static let bars: [CGFloat] = [0.45, 0.7, 0.55, 0.9, 0.65, 0.8, 0.35]

    var body: some View {
        DictationEmptyState(
            title: "Your stats appear here",
            message: "Words, streaks and the apps you dictate into fill in as you go."
        ) {
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(Array(Self.bars.enumerated()), id: \.offset) { index, height in
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(index == Self.bars.count - 1 ? LinearGradient.dashboardLimeBar : LinearGradient.dashboardBar)
                        .frame(width: 26, height: 120 * height)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 120, alignment: .bottom)
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .appGroupedCard()
        }
        .padding(.top, 24)
    }
}

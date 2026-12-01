import SwiftUI

struct DashboardInsightCardBackground: View {
    var cornerRadius: CGFloat = AppTheme.Dashboard.tileRadius

    var body: some View {
        AppGroupedCardBackground(cornerRadius: cornerRadius)
    }
}

extension View {
    func dashboardInsightCardStyle(
        padding: CGFloat = 22,
        alignment: Alignment = .leading
    ) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: alignment)
            .background(DashboardInsightCardBackground())
    }
}

struct DashboardInsightButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DashboardInsightButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct DashboardInsightButtonBody<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let label: Label
    let isPressed: Bool

    var body: some View {
        label
            .foregroundStyle(AppTheme.Text.primary)
            .background {
                Capsule()
                    .fill(AppTheme.GroupedCard.fill)
                    .overlay(Capsule().strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
                    .overlay {
                        if isHovered || isPressed {
                            Capsule().fill(AppTheme.Insights.hover)
                        }
                    }
                    .shadow(color: AppTheme.GroupedCard.shadow, radius: 2, y: 1)
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? (isPressed ? 0.8 : 1) : 0.45)
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
    }
}

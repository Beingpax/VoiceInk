import SwiftUI

/// Picks the Insights period. `.compact` uses a popover for narrow windows.
struct InsightsPeriodSwitcher: View {
    enum Style {
        case segmented
        case compact
    }

    @Binding var selection: DashboardInsightPeriod
    var style: Style = .segmented

    var body: some View {
        Group {
            switch style {
            case .segmented:
                InsightsSegmentedControl(
                    selection: $selection,
                    options: DashboardInsightPeriod.allCases.map { (value: $0, title: $0.shortTitle) },
                    size: .regular
                )
            case .compact:
                InsightsPeriodMenuButton(selection: $selection)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Insights period")
    }
}

private struct InsightsPeriodMenuButton: View {
    @Binding var selection: DashboardInsightPeriod
    @State private var isPresented = false
    @State private var isHovered = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 7) {
                Text(selection.title)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(AppTheme.Text.primary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background {
                Capsule()
                    .fill(AppTheme.GroupedCard.fill)
                    .overlay(Capsule().strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
                    .overlay {
                        if isHovered || isPresented {
                            Capsule().fill(AppTheme.Surface.subtle)
                        }
                    }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { isHovered = $0 }
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(spacing: 2) {
                ForEach(DashboardInsightPeriod.allCases) { period in
                    InsightsPeriodRow(title: period.title, isSelected: period == selection) {
                        selection = period
                        isPresented = false
                    }
                }
            }
            .padding(6)
            .frame(width: 190)
        }
        .accessibilityValue(Text(selection.title))
    }
}

private struct InsightsPeriodRow: View {
    let title: LocalizedStringKey
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(AppTheme.Text.primary)

                Spacer(minLength: 8)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AppTheme.Accent.primary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                    .fill(isHovered ? AppTheme.Surface.subtle : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

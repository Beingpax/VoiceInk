import SwiftUI

struct TriggerTemplateRow: View {
    let template: TriggerTemplate
    let group: ModeTriggerGroup
    let isAdded: Bool
    let isLoadingApps: Bool
    let onToggle: (ModeTriggerGroup) -> Void

    private var state: TriggerRowState {
        if isAdded { return .added }
        return isLoadingApps || group.isEmpty ? .unavailable : .addable
    }

    var body: some View {
        TriggerListRow(title: Text(template.name), state: state) {
            onToggle(group)
        } leading: {
            TriggerSymbol(systemName: template.systemImage)
        } accessory: {
            if !group.isEmpty {
                TriggerGroupPreviewStack(appConfigs: group.appConfigs, urlConfigs: group.urlConfigs, tileSize: 24)
            }
        }
        .help(isAdded ? String(localized: "Remove \(template.name) triggers") : group.summaryText)
    }
}

enum TriggerRowState {
    case addable
    case added
    case unavailable
}

struct TriggerListRow<Leading: View, Accessory: View>: View {
    let title: Text
    var subtitle: Text?
    let state: TriggerRowState
    let action: () -> Void
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let accessory: () -> Accessory

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                leading()

                VStack(alignment: .leading, spacing: 1) {
                    title
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(state == .unavailable ? AppTheme.Text.secondary : AppTheme.Text.primary)
                    if let subtitle {
                        subtitle
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.Text.secondary)
                    }
                }
                .lineLimit(1)

                Spacer(minLength: 8)

                accessory()

                stateIcon
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 18)
            }
            .padding(.horizontal, ModelCatalogLayout.rowInset)
            .padding(.vertical, 8)
            .background(background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state == .unavailable)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var stateIcon: some View {
        switch state {
        case .added:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(AppTheme.Accent.primary)
        case .addable:
            Image(systemName: "plus.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(AppTheme.Text.secondary)
        case .unavailable:
            Color.clear
        }
    }

    private var background: Color {
        if state == .added { return AppTheme.Accent.fill }
        return isHovered && state != .unavailable ? AppTheme.Surface.subtle : .clear
    }
}

extension TriggerListRow where Accessory == EmptyView {
    init(
        title: Text,
        subtitle: Text? = nil,
        state: TriggerRowState,
        action: @escaping () -> Void,
        @ViewBuilder leading: @escaping () -> Leading
    ) {
        self.init(title: title, subtitle: subtitle, state: state, action: action, leading: leading) { EmptyView() }
    }
}

struct TriggerListHeading: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

extension View {
    /// Draws the divider above a row in a grouped card; pass false for the first row.
    func listDivider(_ isShown: Bool) -> some View {
        overlay(alignment: .top) {
            if isShown {
                Divider().opacity(0.6)
            }
        }
    }
}

struct TriggerSymbol: View {
    let systemName: String
    var size: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: max(7, size * 0.25), style: .continuous)

        Image(systemName: systemName)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(AppTheme.Text.primary)
            .frame(width: size, height: size)
            .background(shape.fill(AppTheme.Surface.control))
            .overlay(shape.stroke(AppTheme.Border.control.opacity(0.35), lineWidth: 1))
    }
}

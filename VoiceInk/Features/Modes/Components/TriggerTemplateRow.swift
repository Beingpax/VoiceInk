import SwiftUI

struct TriggerTemplateRow: View {
    let template: TriggerTemplate
    let group: ModeTriggerGroup
    let isAdded: Bool
    let isLoadingApps: Bool
    let onToggle: (ModeTriggerGroup) -> Void

    private var isDisabled: Bool {
        isLoadingApps || (!isAdded && group.isEmpty)
    }

    private var cardBackground: Color {
        isAdded ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) : Color.clear
    }

    private var cardBorder: Color {
        isAdded ? Color(nsColor: .separatorColor) : AppTheme.Border.control
    }

    var body: some View {
        Button {
            guard !isDisabled else { return }
            onToggle(group)
        } label: {
            HStack(spacing: 10) {
                TriggerSymbol(systemName: template.systemImage)

                Text(template.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer()

                if !group.isEmpty {
                    TriggerGroupPreviewStack(appConfigs: group.appConfigs, urlConfigs: group.urlConfigs, tileSize: 24)
                        .padding(.trailing, 4)
                }

                if isAdded {
                    Image(appSymbol: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22, height: 22)
                } else if !isDisabled {
                    Image(appSymbol: "plus.circle.fill")
                        .font(.system(size: 14, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(cardBackground)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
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
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
            }
            .padding(.horizontal, 12)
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
            Image(appSymbol: "checkmark.circle.fill")
                .foregroundStyle(AppTheme.Accent.primary)
        case .addable:
            Image(appSymbol: "plus.circle.fill")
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

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(AppTheme.Surface.control)
                .frame(width: 28, height: 28)

            Image(appSymbol: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
        }
    }
}

import SwiftUI

// Shared buttons: Liquid Glass on macOS 26 and later, bordered styles before that.
extension View {
    /// The main action, e.g. Save.
    @ViewBuilder
    func glassPrimaryButton(_ size: ControlSize = .small) -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        } else {
            buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        }
    }

    /// Everything else, e.g. Copy or Edit.
    @ViewBuilder
    func glassSecondaryButton(_ size: ControlSize = .small) -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        } else {
            buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        }
    }

    /// Primary until the job is done, then secondary (Connect becomes Refresh, for example).
    @ViewBuilder
    func glassButton(prominent: Bool, _ size: ControlSize = .small) -> some View {
        if prominent {
            glassPrimaryButton(size)
        } else {
            glassSecondaryButton(size)
        }
    }
}

struct GlassCloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(macOS 26.0, *) {
            Button(action: action) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel(Text("Close"))
        } else {
            AppIconButton(
                systemName: "xmark",
                help: "Close",
                size: 28,
                iconSize: 14,
                cornerRadius: AppTheme.Radius.large,
                action: action
            )
        }
    }
}

/// A round icon button, e.g. the arrows in History's full view. `isActive` marks an open popover.
struct GlassIconButton: View {
    let systemImage: String
    let help: LocalizedStringKey
    let isActive: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(systemImage: String, help: LocalizedStringKey, isActive: Bool = false, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.help = help
        self.isActive = isActive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isActive ? AppTheme.Accent.primary : AppTheme.Text.secondary)
                .frame(width: 28, height: 28)
                .modifier(GlassCircleBackground(isActive: isActive))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .help(help)
        .accessibilityLabel(Text(help))
    }
}

private struct GlassCircleBackground: ViewModifier {
    let isActive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(
                isActive ? .regular.tint(AppTheme.Accent.primary.opacity(0.25)).interactive() : .regular.interactive(),
                in: Circle()
            )
        } else {
            content.background(Circle().fill(isActive ? AppTheme.Accent.fill : AppTheme.Surface.controlActive))
        }
    }
}

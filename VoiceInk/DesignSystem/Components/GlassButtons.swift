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

/// A round icon-only button, e.g. a settings gear. `isActive` marks an open popover or panel.
struct GlassIconButton: View {
    let systemImage: String
    let help: LocalizedStringKey
    let isActive: Bool
    let tint: Color?
    let rotation: Angle
    let size: CGFloat
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(
        systemImage: String,
        help: LocalizedStringKey,
        isActive: Bool = false,
        tint: Color? = nil,
        rotation: Angle = .zero,
        size: CGFloat = 28,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.help = help
        self.isActive = isActive
        self.tint = tint
        self.rotation = rotation
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 3 / 7, weight: .bold))
                .foregroundStyle(isActive ? AppTheme.Accent.primary : (tint ?? AppTheme.Text.secondary))
                .rotationEffect(rotation)
                .frame(width: size, height: size)
                .modifier(GlassCircleBackground(isActive: isActive))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .help(help)
        .accessibilityLabel(Text(help))
    }
}

struct GlassCircleBackground: ViewModifier {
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

/// A text button with an optional icon and shortcut hint, e.g. Export in History or Paste Text in Quick History.
struct GlassCommandButton: View {
    let title: LocalizedStringKey
    let systemImage: String?
    let shortcut: String?
    let isDestructive: Bool
    let action: () -> Void

    init(
        _ title: LocalizedStringKey,
        systemImage: String? = nil,
        shortcut: String? = nil,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.isDestructive = isDestructive
        self.action = action
    }

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .lineLimit(1)
                if let shortcut {
                    Text(verbatim: shortcut)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.Text.muted)
                }
            }
            .foregroundStyle(isDestructive ? AppTheme.Status.error : AppTheme.Text.primary)
            .fixedSize()
        }
        .glassSecondaryButton(.regular)
    }
}

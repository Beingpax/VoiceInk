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
                    .font(.callout.weight(.bold))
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
                action: action
            )
        }
    }
}

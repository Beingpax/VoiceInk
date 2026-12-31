import SwiftUI

struct AppCardBackground: View {
    var isSelected: Bool = false
    var cornerRadius: CGFloat = AppTheme.Radius.xlarge

    var body: some View {
        AppGroupedCardBackground(cornerRadius: cornerRadius)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(AppTheme.Accent.border, lineWidth: 1.5)
                }
            }
    }
}

/// The card behind grouped lists. Use `.appGroupedCard()` so the content is clipped to match.
struct AppGroupedCardBackground: View {
    var cornerRadius: CGFloat = AppTheme.Radius.xlarge

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(AppTheme.GroupedCard.fill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1)
            )
            .shadow(color: AppTheme.GroupedCard.shadow, radius: 2, y: 1)
    }
}

extension View {
    func appGroupedCard(cornerRadius: CGFloat = AppTheme.Radius.xlarge) -> some View {
        clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(AppGroupedCardBackground(cornerRadius: cornerRadius))
    }
}

/// The glass behind cards that float over other apps.
private struct FloatingCardSurface<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let shape: S

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(AppTheme.Surface.window, in: shape)
        } else if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background {
                VisualEffectView(material: .popover, blendingMode: .behindWindow)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func floatingCardSurface(
        in shape: some Shape = RoundedRectangle(cornerRadius: AppTheme.Radius.large, style: .continuous)
    ) -> some View {
        modifier(FloatingCardSurface(shape: shape))
    }
}

struct AppSurfaceBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            colorScheme == .dark ? AppTheme.Backdrop.darkTint : AppTheme.Backdrop.tint
        }
    }
}

struct AppWindowBackground: View {
    var body: some View {
        AppSurfaceBackground()
            .ignoresSafeArea()
    }
}

struct HUDPanelBackground: View {
    var cornerRadius: CGFloat = AppTheme.Radius.large

    var body: some View {
        ZStack {
            AppTheme.HUD.translucentBackground
            LinearGradient(
                colors: [AppTheme.HUD.translucentBackground, AppTheme.HUD.gradientBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                .opacity(0.05)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

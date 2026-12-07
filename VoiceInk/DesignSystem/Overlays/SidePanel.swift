import SwiftUI

struct SidePanel<PanelContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let width: CGFloat
    let dismissOnExitCommand: Bool
    @ViewBuilder let panel: () -> PanelContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private let cornerRadius = AppTheme.Radius.large
    // Extra offset so the shadow finishes off-screen.
    private let offscreenOvershoot: CGFloat = 48

    // No bounce: an overshoot would gap the window edge.
    private var animation: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return .smooth(duration: isPresented ? 0.34 : 0.3)
    }

    private func dismiss() {
        isPresented = false
    }

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(!isPresented)
            .overlay(alignment: .trailing) { panelOverlay }
            // On the page, so Escape works wherever focus is.
            .onExitCommand(perform: isPresented && dismissOnExitCommand ? dismiss : nil)
    }

    private var panelOverlay: some View {
        GeometryReader { geometry in
            ZStack(alignment: .trailing) {
                if isPresented {
                    let panelWidth = min(width, geometry.size.width)

                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(perform: dismiss)
                        .padding(.trailing, panelWidth)
                        .accessibilityHidden(true)

                    panelSurface
                        .frame(width: panelWidth)
                        .transition(reduceMotion ? .opacity : .offset(x: panelWidth + offscreenOvershoot))
                        .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            // Scoped here so page changes don't animate along with the panel.
            .animation(animation, value: isPresented)
        }
        .clipped()
        .ignoresSafeArea()
    }

    private var panelSurface: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: cornerRadius,
            bottomLeadingRadius: cornerRadius,
            style: .continuous
        )
        return panel()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { SidePanelSurface(shape: shape, cornerRadius: cornerRadius) }
            .clipShape(shape)
            .contentShape(shape)
            // Outside the clip so the shadow shows.
            .background {
                shape
                    .fill(AppTheme.Surface.window)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.06), radius: 12, x: -2)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }
}

private struct SidePanelSurface: View {
    let shape: UnevenRoundedRectangle
    let cornerRadius: CGFloat

    var body: some View {
        VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            .overlay(AppTheme.Backdrop.chrome)
            .overlay {
                shape
                    .stroke(AppTheme.Border.control.opacity(0.55), lineWidth: 2)
                    .clipShape(shape)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: cornerRadius + 2)
                    }
            }
    }
}

struct SidePanelBackground: View {
    var body: some View {
        AppSurfaceBackground()
    }
}

extension View {
    func sidePanel<Content: View>(
        isPresented: Binding<Bool>,
        width: CGFloat = 400,
        dismissOnExitCommand: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(
            SidePanel(
                isPresented: isPresented,
                width: width,
                dismissOnExitCommand: dismissOnExitCommand,
                panel: content
            ))
    }
}

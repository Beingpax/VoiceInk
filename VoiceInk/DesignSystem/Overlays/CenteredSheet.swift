import SwiftUI

enum CenteredSheetMotion {
    static let duration: Double = 0.2
}

enum CenteredSheetSize {
    case page
    /// Centered over the whole window; the views behind add their own `sheetBackdropBlur`.
    case prompt
}

extension View {
    func sheetBackdropBlur(_ isActive: Bool) -> some View {
        blur(radius: isActive ? 3 : 0)
    }

    /// Shows `item` as a centered sheet over this view: the view behind blurs and dims, and the
    /// sheet fades and scales in. Swapping to another item replaces the sheet without animating.
    func centeredSheet<Item: Identifiable, Sheet: View>(
        item: Item?,
        size: CenteredSheetSize = .page,
        dismissesOnBackgroundClick: Bool = true,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping (Item) -> Sheet
    ) -> some View {
        modifier(
            CenteredSheetPresentation(
                item: item,
                size: size,
                dismissesOnBackgroundClick: dismissesOnBackgroundClick,
                onDismiss: onDismiss,
                sheet: content
            ))
    }
}

private struct CenteredSheetPresentation<Item: Identifiable, Sheet: View>: ViewModifier {
    let item: Item?
    let size: CenteredSheetSize
    let dismissesOnBackgroundClick: Bool
    let onDismiss: () -> Void
    let sheet: (Item) -> Sheet

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPresented: Bool { item != nil }

    func body(content: Content) -> some View {
        ZStack {
            // Kept mounted, so the page keeps its state (e.g. scroll position) behind the sheet.
            content
                .sheetBackdropBlur(isPresented && size == .page)
                .allowsHitTesting(!isPresented)
                .disabled(isPresented)
                .accessibilityHidden(isPresented)
                .zIndex(0)

            // Always mounted and already under the title bar, so the sheet never shifts by that inset mid-transition.
            ZStack {
                // Fixed stacking order, so nothing flashes in front of the sheet on close.
                if isPresented {
                    AppTheme.Surface.scrim
                        .ignoresSafeArea()
                        // Reaches under the sidebar so its rounded corners are dimmed too.
                        .padding(.leading, -SidebarLayout.trailingRadius)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if dismissesOnBackgroundClick { onDismiss() }
                        }
                        // A prompt covers the title bar, so this keeps the window movable.
                        .gesture(WindowDragGesture(), isEnabled: size == .prompt)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                        .zIndex(1)
                }

                if let item {
                    CenteredSheet(size: size) { sheet(item) }
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                        .zIndex(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container, edges: .top)
            .zIndex(1)
        }
        // Fade only on open and close.
        .animation(reduceMotion ? nil : .easeInOut(duration: CenteredSheetMotion.duration), value: isPresented)
    }
}

/// The card itself: sized from the window, grows within limits, and stays centered with even space around it.
struct CenteredSheet<Content: View>: View {
    var size: CenteredSheetSize = .page
    @ViewBuilder let content: () -> Content

    /// Room for the title bar, since the layer extends under it.
    private static var titleBarInset: CGFloat { 28 }
    private static var margin: CGFloat { 24 }

    var body: some View {
        GeometryReader { proxy in
            sheet(in: proxy.size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, topInset)
        }
    }

    private var topInset: CGFloat {
        size == .prompt ? 0 : Self.titleBarInset
    }

    @ViewBuilder
    private func sheet(in available: CGSize) -> some View {
        let maxWidth = max(0, available.width - Self.margin * 2)
        let maxHeight = max(0, available.height - topInset - Self.margin * 2)

        switch size {
        case .page:
            content()
                .frame(
                    width: min(maxWidth, min(max(available.width * 0.72, 660), 1120)),
                    height: min(maxHeight, min(max(available.height * 0.78, 420), 820))
                )
                .modifier(SheetSurface())
        case .prompt:
            ViewThatFits(in: .vertical) {
                content()
                ScrollView { content() }
            }
            .frame(width: min(maxWidth, min(max(available.width * 0.6, 620), 820)))
            .modifier(SheetSurface())
            .frame(maxHeight: maxHeight)
        }
    }
}

private struct SheetSurface: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.xlarge, style: .continuous)

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    AppSurfaceBackground()
                    AppTheme.GroupedCard.fill
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
            // Outside the clip so the shadow shows.
            .background {
                shape
                    .fill(AppTheme.Surface.window)
                    .shadow(color: AppTheme.Shadow.lifted, radius: 30, y: 14)
            }
    }
}

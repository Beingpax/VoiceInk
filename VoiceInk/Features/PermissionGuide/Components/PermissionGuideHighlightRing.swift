import SwiftUI

/// Circles what to click, both on the real button and in the drawings.
struct PermissionGuideHighlightRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        Capsule()
            .strokeBorder(AppTheme.Accent.primary, lineWidth: 2)
            .background(
                Capsule()
                    .stroke(AppTheme.Accent.primary, lineWidth: isPulsing ? 12 : 2)
                    .opacity(isPulsing ? 0 : 0.5)
            )
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                    isPulsing = true
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    func highlightRing(margin: CGFloat) -> some View {
        overlay(PermissionGuideHighlightRing().padding(-margin))
    }
}

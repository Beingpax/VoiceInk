import SwiftUI

struct CopyIconButton: View {
    let textToCopy: String
    var accessibilityLabel: LocalizedStringResource = "Copy"
    @State private var copied = false

    var body: some View {
        Button(action: copy) {
            Image(appSymbol: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(copied ? AppTheme.Status.positive : AppTheme.Selection.foreground)
                .frame(width: 16, height: 16)
        }
        .appGlassButtonStyle(shape: .circle)
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }

    private func copy() {
        let _ = ClipboardManager.copyToClipboard(textToCopy)
        CopyFeedback.flash($copied, showing: .default, hiding: .default)
    }
}

enum CopyFeedback {
    static let duration: TimeInterval = 1.5

    @MainActor
    static func flash(_ isShowing: Binding<Bool>, showing: Animation? = nil, hiding: Animation? = nil) {
        withAnimation(showing) { isShowing.wrappedValue = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            withAnimation(hiding) { isShowing.wrappedValue = false }
        }
    }
}

extension View {
    func hoverCopyButton(
        textToCopy: String,
        accessibilityLabel: LocalizedStringResource = "Copy",
        alignment: Alignment = .bottomTrailing,
        padding: EdgeInsets = EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 8)
    ) -> some View {
        modifier(
            HoverCopyButtonModifier(
                textToCopy: textToCopy,
                accessibilityLabel: accessibilityLabel,
                alignment: alignment,
                padding: padding
            )
        )
    }
}

private struct HoverCopyButtonModifier: ViewModifier {
    let textToCopy: String
    let accessibilityLabel: LocalizedStringResource
    let alignment: Alignment
    let padding: EdgeInsets

    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: alignment) {
                if isHovering {
                    CopyIconButton(textToCopy: textToCopy, accessibilityLabel: accessibilityLabel)
                        .padding(padding)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isHovering = hovering
                }
            }
    }
}

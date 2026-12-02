import SwiftUI

struct CopyIconButton: View {
    let textToCopy: String
    var accessibilityLabel: LocalizedStringResource = "Copy"
    @State private var copied = false

    var body: some View {
        Button(action: copy) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(copied ? AppTheme.Status.positive : AppTheme.Selection.foreground)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                        .fill(AppTheme.Surface.window.opacity(0.92))
                        .overlay {
                            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                                .strokeBorder(AppTheme.Border.card, lineWidth: 1)
                        }
                )
        }
        .buttonStyle(.plain)
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }

    private func copy() {
        let _ = ClipboardManager.copyToClipboard(textToCopy)
        CopyFeedback.flash($copied, showing: .default, hiding: .default)
    }
}

/// The brief "Copied" state copy buttons show after copying.
enum CopyFeedback {
    static let duration: TimeInterval = 1.5

    /// Turns `isShowing` on, then off again after `duration`.
    @MainActor
    static func flash(_ isShowing: Binding<Bool>, showing: Animation? = nil, hiding: Animation? = nil) {
        withAnimation(showing) { isShowing.wrappedValue = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            withAnimation(hiding) { isShowing.wrappedValue = false }
        }
    }
}

import AppKit
import SwiftUI

/// A see-through panel over System Settings that never takes the keyboard.
@MainActor
final class PermissionGuidePanel {
    private let panel: NSPanel
    private(set) var isShown = false

    init(content: some View, passesClicksThrough: Bool = false) {
        // Borderless panels never become key, so typing stays in the password field.
        panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Inside a plain view, so SwiftUI layout can't resize the panel.
        let hostingView = NSHostingView(rootView: content)
        hostingView.sizingOptions = []
        hostingView.autoresizingMask = [.width, .height]
        let container = NSView(frame: .zero)
        container.addSubview(hostingView)
        panel.contentView = container

        panel.isFloatingPanel = true
        // Above the app picker, which System Settings opens at the modal level.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.modalPanel.rawValue + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = !passesClicksThrough
        panel.ignoresMouseEvents = passesClicksThrough
        panel.alphaValue = 0
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    func show(at frame: CGRect) {
        if panel.frame != frame {
            let isResized = panel.frame.size != frame.size
            panel.setFrame(frame, display: true)
            // The shadow follows the content, which draws on the next pass.
            if isResized {
                DispatchQueue.main.async { [panel] in panel.invalidateShadow() }
            }
        }
        guard !isShown else { return }
        isShown = true
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        fade(to: 1, duration: 0.2)
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        fade(to: 0, duration: 0.12) { [weak self] in
            // It may have come back while it was fading out.
            guard let self, !self.isShown else { return }
            self.panel.orderOut(nil)
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = alpha
        } completionHandler: {
            Task { @MainActor in completion?() }
        }
    }
}

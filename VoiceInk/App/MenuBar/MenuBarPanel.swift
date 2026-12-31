import AppKit

enum MenuBarPanelLayout {
    static let width: CGFloat = 300
    static let cornerRadius: CGFloat = 12
    static let gap: CGFloat = 4
    static let screenMargin: CGFloat = 8
    static let contentInsets: CGFloat = 6
    static let contentWidth: CGFloat = width - contentInsets * 2
    static let minimumHeight: CGFloat = 60
}

enum MenuBarPanelPositioning {
    /// Places the panel just below the menu bar, horizontally centered on the status item
    /// button, and clamps it so it stays on the screen.
    static func frame(anchor: NSRect?, panelSize: NSSize, screenFrame: NSRect) -> NSRect {
        let anchor = anchor ?? NSRect(
            x: screenFrame.midX,
            y: screenFrame.maxY - NSStatusBar.system.thickness,
            width: 0,
            height: 0
        )

        var x = anchor.midX - panelSize.width / 2
        let minX = screenFrame.minX + MenuBarPanelLayout.screenMargin
        let maxX = screenFrame.maxX - MenuBarPanelLayout.screenMargin - panelSize.width
        if maxX >= minX {
            x = min(max(x, minX), maxX)
        } else {
            x = screenFrame.minX + (screenFrame.width - panelSize.width) / 2
        }

        let minY = screenFrame.minY + MenuBarPanelLayout.screenMargin
        let maxY = screenFrame.maxY - MenuBarPanelLayout.screenMargin - panelSize.height
        var y = anchor.minY - MenuBarPanelLayout.gap - panelSize.height
        if maxY >= minY {
            y = min(max(y, minY), maxY)
        } else {
            y = minY
        }

        return NSRect(x: x.rounded(), y: y.rounded(), width: panelSize.width, height: panelSize.height)
    }

    /// Height available for the panel between the bottom of the menu bar and the bottom of
    /// the screen, so tall content scrolls instead of extending off-screen.
    static func maximumPanelHeight(anchor: NSRect?, screenFrame: NSRect) -> CGFloat {
        let menuBarBottom = anchor?.minY ?? (screenFrame.maxY - NSStatusBar.system.thickness)
        let topBounded = min(menuBarBottom, screenFrame.maxY)
        let available = topBounded - MenuBarPanelLayout.gap - MenuBarPanelLayout.screenMargin - screenFrame.minY
        let screenBounded = screenFrame.height - MenuBarPanelLayout.screenMargin * 2
        return max(MenuBarPanelLayout.minimumHeight, min(available, screenBounded))
    }
}

/// Popup panel for the menu bar icon.
///
/// A SwiftUI `MenuBarExtra` with `.menu` style is backed by an `NSMenu`, which macOS 27 no
/// longer renders above another app's full-screen Space when owned by a regular-activation
/// app. A nonactivating `.fullScreenAuxiliary` panel is presented in the active Space, so the
/// menu stays usable while another app is full screen.
final class MenuBarPanel: NSPanel {
    var onEscape: (() -> Void)?
    /// Handles key presses other than Escape. Return `true` to consume the event.
    var onKeyDown: ((NSEvent) -> Bool)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 {
                onEscape?()
                return
            }
            if onKeyDown?(event) == true {
                return
            }
        }

        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

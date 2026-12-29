import AppKit
import SwiftUI

/// Owns the menu bar status item and its popup panel.
///
/// The status item is created with AppKit instead of SwiftUI's `MenuBarExtra` so the menu can
/// be presented in a nonactivating `NSPanel` that joins full-screen Spaces. See
/// `MenuBarPanel` for details.
final class MenuBarStatusItemController: NSObject {
    typealias RootViewFactory = (
        _ onDismiss: @escaping () -> Void,
        _ onContentHeightChange: @escaping (CGFloat) -> Void
    ) -> AnyView

    private let makeRootView: RootViewFactory

    private var statusItem: NSStatusItem?
    private var panel: MenuBarPanel?
    private var hostingController: NSHostingController<AnyView>?
    private var contentHeight: CGFloat = 0
    private var maximumPanelHeight: CGFloat?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var applicationObservers: [NSObjectProtocol] = []

    init(makeRootView: @escaping RootViewFactory) {
        self.makeRootView = makeRootView
        super.init()
    }

    deinit {
        removeDismissalMonitoring()
    }

    func install() {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.makeStatusBarImage()
            button.imagePosition = .imageOnly
            button.toolTip = "VoiceInk"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        statusItem = item
    }

    private static func makeStatusBarImage() -> NSImage? {
        guard let image = NSImage(named: "menuBarIcon") else { return nil }

        let ratio = image.size.height / image.size.width
        image.size.height = 22
        image.size.width = 22 / ratio
        image.isTemplate = true
        return image
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        togglePanel()
    }

    func togglePanel() {
        if let panel, panel.isVisible {
            dismissPanel()
        } else {
            showPanel()
        }
    }

    func dismissPanel() {
        removeDismissalMonitoring()

        guard let panel else { return }

        panel.onEscape = nil
        panel.onKeyDown = nil
        panel.orderOut(nil)
        panel.close()
        self.panel = nil
        hostingController = nil
        maximumPanelHeight = nil
        statusItem?.button?.highlight(false)
    }

    private func showPanel() {
        guard let button = statusItem?.button else { return }

        let panel = makePanelIfNeeded()
        positionPanel(panel, relativeTo: button)
        panel.makeKeyAndOrderFront(nil)
        button.highlight(true)
        installDismissalMonitoring()
    }

    private func makePanelIfNeeded() -> MenuBarPanel {
        if let panel {
            return panel
        }

        let panel = MenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: MenuBarPanelLayout.width, height: 1)
        )
        let rootView = makeRootView(
            { [weak self] in
                self?.dismissPanel()
            },
            { [weak self] height in
                self?.contentHeightDidChange(height)
            }
        )

        let controller = NSHostingController(rootView: rootView)
        controller.view.frame = NSRect(x: 0, y: 0, width: MenuBarPanelLayout.width, height: 1)
        panel.contentView = controller.view
        controller.view.layoutSubtreeIfNeeded()

        let measuredHeight = controller.view.fittingSize.height
        if measuredHeight > 1 {
            contentHeight = measuredHeight.rounded(.up)
        } else if contentHeight <= 1 {
            contentHeight = 320
        }
        panel.setContentSize(NSSize(width: MenuBarPanelLayout.width, height: contentHeight))

        panel.onEscape = { [weak self] in
            self?.dismissPanel()
        }
        panel.onKeyDown = { [weak self] event in
            self?.handlePanelKeyDown(event) ?? false
        }

        hostingController = controller
        self.panel = panel
        return panel
    }

    private func positionPanel(_ panel: MenuBarPanel, relativeTo button: NSStatusBarButton) {
        let anchor: NSRect? = {
            guard let window = button.window else { return nil }
            return window.convertToScreen(button.convert(button.bounds, to: nil))
        }()
        let mouseLocation = NSEvent.mouseLocation
        let screen = button.window?.screen
            ?? NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
        guard let screenFrame = screen?.frame else {
            panel.center()
            return
        }

        let availableHeight = MenuBarPanelPositioning.maximumPanelHeight(
            anchor: anchor,
            screenFrame: screenFrame
        )
        maximumPanelHeight = availableHeight

        let displayHeight = min(max(contentHeight, 1), max(availableHeight, 1))
        let size = NSSize(width: MenuBarPanelLayout.width, height: displayHeight)
        let frame = MenuBarPanelPositioning.frame(
            anchor: anchor,
            panelSize: size,
            screenFrame: screenFrame
        )
        panel.setFrame(frame, display: false)
    }

    private func contentHeightDidChange(_ height: CGFloat) {
        guard height > 1 else { return }

        let newContentHeight = height.rounded(.up)
        guard abs(newContentHeight - contentHeight) > 0.5 else { return }

        contentHeight = newContentHeight

        guard let panel, panel.isVisible else { return }

        let newHeight = min(newContentHeight, max(maximumPanelHeight ?? newContentHeight, 1))
        guard abs(panel.frame.height - newHeight) > 0.5 else { return }

        var frame = panel.frame
        let topEdge = frame.maxY
        frame.size = NSSize(width: MenuBarPanelLayout.width, height: newHeight)
        frame.origin.y = topEdge - newHeight
        panel.setFrame(frame, display: true)
    }

    private func handlePanelKeyDown(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        guard modifiers.isEmpty else { return false }

        switch event.keyCode {
        case 125:
            postPanelKeyAction("down")
            return true
        case 126:
            postPanelKeyAction("up")
            return true
        case 36, 76:
            postPanelKeyAction("return")
            return true
        default:
            guard let characters = event.charactersIgnoringModifiers,
                characters.count == 1,
                let character = characters.first,
                character.isLetter || character.isNumber
            else {
                return false
            }

            postPanelKeyAction("character", characters: String(character))
            return true
        }
    }

    private func postPanelKeyAction(_ action: String, characters: String? = nil) {
        var userInfo: [String: Any] = ["action": action]
        if let characters {
            userInfo["characters"] = characters
        }

        NotificationCenter.default.post(
            name: .menuBarPanelKeyDown,
            object: nil,
            userInfo: userInfo
        )
    }

    private func installDismissalMonitoring() {
        guard globalMouseMonitor == nil, localMouseMonitor == nil else { return }

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor in
                self?.handleMouseDown(atScreenLocation: location)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            if let location = event.window?.convertPoint(toScreen: event.locationInWindow) {
                Task { @MainActor in
                    self?.handleMouseDown(atScreenLocation: location)
                }
            }
            return event
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier

        workspaceObservers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication
                guard application?.processIdentifier != ownPID else { return }

                Task { @MainActor in
                    self?.dismissPanelIfVisible()
                }
            }
        )

        workspaceObservers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.dismissPanelIfVisible()
                }
            }
        )

        applicationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.dismissPanelIfVisible()
                }
            }
        )
    }

    private func removeDismissalMonitoring() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }

        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        for observer in applicationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        applicationObservers.removeAll()
    }

    private func handleMouseDown(atScreenLocation location: NSPoint) {
        guard let panel, panel.isVisible else { return }

        if let statusRect = statusItemScreenRect(), statusRect.contains(location) {
            return
        }

        if panel.frame.contains(location) {
            return
        }

        dismissPanel()
    }

    private func statusItemScreenRect() -> NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func dismissPanelIfVisible() {
        guard panel?.isVisible == true else { return }
        dismissPanel()
    }
}

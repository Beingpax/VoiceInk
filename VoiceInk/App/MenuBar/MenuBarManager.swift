import AppKit
import SwiftUI

class MenuBarManager: ObservableObject {
    @Published var isMenuBarOnly: Bool {
        didSet {
            UserDefaults.standard.set(isMenuBarOnly, forKey: "IsMenuBarOnly")
            applyActivationPolicy()
        }
    }

    private var engine: VoiceInkEngine?
    private var statusItemController: MenuBarStatusItemController?
    private var openWindowAction: OpenWindowAction?
    private var hasPendingShowMainWindowRequest = false
    private var configuredActivationPolicy: NSApplication.ActivationPolicy {
        isMenuBarOnly ? .accessory : .regular
    }

    init() {
        self.isMenuBarOnly = UserDefaults.standard.bool(forKey: "IsMenuBarOnly")
        applyActivationPolicy()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(userFacingWindowWillClose),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showMainWindowRequested(_:)),
            name: .showMainWindowRequested,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func userFacingWindowWillClose(_ notification: Notification) {
        guard isMenuBarOnly,
            let window = notification.object as? NSWindow,
            window.level == .normal,
            window.styleMask.contains(.titled)
        else {
            return
        }

        AppPresentationPolicy.restoreAccessoryIfNeededAfterUserFacingWindowClosed()
    }

    func configure(engine: VoiceInkEngine) {
        self.engine = engine
    }

    func configure(statusItemController: MenuBarStatusItemController) {
        self.statusItemController = statusItemController
    }

    func installStatusItem() {
        statusItemController?.install()
    }

    func setOpenWindowAction(_ action: OpenWindowAction) {
        openWindowAction = action

        if hasPendingShowMainWindowRequest {
            hasPendingShowMainWindowRequest = false
            showMainWindow()
        }
    }

    @objc private func showMainWindowRequested(_ notification: Notification) {
        if Thread.isMainThread {
            showMainWindow()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.showMainWindow()
            }
        }
    }

    func showMainWindow() {
        let existingWindow = WindowManager.shared.currentMainWindow()

        if let openWindowAction {
            activateForPresentedWindow()

            if existingWindow == nil {
                WindowManager.shared.prepareForUserRequestedMainWindow()
                openWindowAction(id: AppWindowID.main)
            } else {
                openWindowAction(id: AppWindowID.main)
                WindowManager.shared.showMainWindow()
            }
        } else if existingWindow != nil {
            activateForPresentedWindow()
            WindowManager.shared.showMainWindow()
        } else {
            hasPendingShowMainWindowRequest = true
        }
    }

    func showMainWindowAndNavigate(to destination: String) {
        MainWindowNavigation.shared.navigate(to: destination)
        showMainWindow()
    }

    func toggleMenuBarOnly() {
        isMenuBarOnly.toggle()
    }

    func applyActivationPolicy() {
        let applyPolicy = { [weak self] in
            guard let self else { return }

            NSApplication.shared.setActivationPolicy(self.configuredActivationPolicy)

            if self.isMenuBarOnly {
                WindowManager.shared.hideMainWindow()
            }
        }

        if Thread.isMainThread {
            applyPolicy()
        } else {
            DispatchQueue.main.async(execute: applyPolicy)
        }
    }

    func activateForPresentedWindow() {
        let activate = {
            AppPresentationPolicy.activateForUserFacingWindow()
        }

        if Thread.isMainThread {
            activate()
        } else {
            DispatchQueue.main.async(execute: activate)
        }
    }

    func openQuickHistory() {
        guard let engine else { return }

        // Let the menu bar panel close before making the nonactivating panel key.
        DispatchQueue.main.async {
            QuickHistoryController.shared.show(modelContext: engine.modelContext, engine: engine)
        }
    }
}

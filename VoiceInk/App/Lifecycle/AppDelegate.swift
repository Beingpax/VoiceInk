import Cocoa
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

class AppDelegate: NSObject, NSApplicationDelegate {
    weak var menuBarManager: MenuBarManager?
    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        launchedAsLoginItem = Self.isLoginItemLaunch(NSAppleEventManager.shared().currentAppleEvent)
        WindowManager.shared.configureLaunch(isLoginItem: launchedAsLoginItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if launchedAsLoginItem {
            menuBarManager?.applyActivationPolicy()
            WindowManager.shared.hideMainWindow()
        } else {
            menuBarManager?.activateForPresentedWindow()
            WindowManager.shared.requestMainWindow()
        }
    }

    static func isLoginItemLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        !WindowManager.shared.requestMainWindow()
    }

    /// A running annotation agent is stopped first: its timeout and process group belong to this process.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let processor = AnnotationProcessor.shared
        guard !processor.agentIDs.isEmpty else { return .terminateNow }
        Task { @MainActor in
            await processor.stopAllAgents()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        MeetingRecorder.shared.closeForTermination()
        IdleSleepPrevention.shared.releaseAll()
        CodexPool.shared.shutdown()
        HistoryAccessController.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // Stash URL when app cold-starts to avoid spawning a new window/tab
    var pendingOpenFileURL: URL?

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { SupportedMedia.isSupported(url: $0) }) else {
            return
        }

        if let menuBarManager {
            menuBarManager.activateForPresentedWindow()
        } else {
            AppPresentationPolicy.activateForUserFacingWindow()
        }

        if WindowManager.shared.currentMainWindow() == nil {
            // Cold start: do NOT create a window here to avoid extra window/tab.
            // Defer to SwiftUI's main window scene and let ContentView process this later.
            pendingOpenFileURL = url
            WindowManager.shared.prepareForUserRequestedMainWindow()
            NotificationCenter.default.post(name: .showMainWindowRequested, object: nil)
        } else {
            // Running: focus current window and route in-place to Transcribe Audio
            WindowManager.shared.showMainWindow()
            NotificationCenter.default.post(
                name: .navigateToDestination, object: nil, userInfo: ["destination": "Transcribe Audio"])
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .openFileForTranscription, object: nil, userInfo: ["url": url])
            }
        }
    }
}

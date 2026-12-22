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
    weak var engine: VoiceInkEngine?

    private static let terminationCleanupTimeout: Duration = .seconds(3)
    private var terminationTask: Task<Void, Never>?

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

    func applicationWillTerminate(_ notification: Notification) {
        MeetingRecorder.shared.closeForTermination()
        IdleSleepPrevention.shared.releaseAll()
        CodexPool.shared.shutdown()
        HistoryAccessController.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let agents = AnnotationProcessor.shared
        guard engine != nil || !agents.agentIDs.isEmpty else { return .terminateNow }

        // A second Quit must not start another cleanup or answer twice.
        guard terminationTask == nil else { return .terminateLater }
        terminationTask = Task { @MainActor in
            // GGML aborts at exit if a local model still holds GPU memory, so free models first.
            let modelsFreed = Task<Void, Never> { @MainActor [weak engine] in
                await engine?.prepareForTermination()
            }
            // A running annotation agent's timeout and process group belong to this process.
            await agents.stopAllAgents()
            await Self.wait(for: modelsFreed, atMost: Self.terminationCleanupTimeout)
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private static func wait(for task: Task<Void, Never>, atMost limit: Duration) async {
        let (finished, signal) = AsyncStream.makeStream(of: Void.self)
        Task { await task.value; signal.yield() }
        Task { try? await Task.sleep(for: limit); signal.yield() }
        for await _ in finished { break }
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

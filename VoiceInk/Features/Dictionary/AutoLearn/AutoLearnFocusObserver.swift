import ApplicationServices
import Foundation

enum AutoLearnObservedEvent: Sendable {
    case focus
    /// The pasted-into field's text changed.
    case value
    /// Return or Enter was pressed: the text was committed (usually sent).
    case commit
}

private final class AutoLearnFocusCallbackBridge: @unchecked Sendable {
    let token: AutoLearnPasteToken
    let handler: @Sendable (AutoLearnPasteToken, AutoLearnObservedEvent) -> Void

    init(token: AutoLearnPasteToken,
        handler: @escaping @Sendable (AutoLearnPasteToken, AutoLearnObservedEvent) -> Void) {
        self.token = token
        self.handler = handler
    }

    func notify(_ event: AutoLearnObservedEvent) {
        handler(token, event)
    }
}
private let autoLearnFocusCallback: AXObserverCallback = { _, _, notification, refcon in
    guard let refcon else { return }
    let bridge = Unmanaged<AutoLearnFocusCallbackBridge>.fromOpaque(refcon).takeUnretainedValue()
    bridge.notify(CFEqual(notification, kAXValueChangedNotification as CFString) ? .value : .focus)
}
private let autoLearnCommitKeyCallback: CGEventTapCallBack = { _, type, event, refcon in
    // 36 is Return, 76 is the keypad Enter key.
    if type == .keyDown, let refcon,
        [36, 76].contains(event.getIntegerValueField(.keyboardEventKeycode))
    {
        Unmanaged<AutoLearnFocusCallbackBridge>.fromOpaque(refcon).takeUnretainedValue().notify(.commit)
    }
    return Unmanaged.passUnretained(event)
}

final class AutoLearnFocusObserver: @unchecked Sendable {
    private struct State {
        var generation: UUID?
        var runLoop: CFRunLoop?
        var shouldRun: Bool = false
    }

    private let lock = NSLock()
    private var state = State()

    /// Watches focus in the app, text changes in `targetElement`, and Return/Enter.
    func start(
        processID: pid_t,
        targetElement: AXUIElement,
        token: AutoLearnPasteToken,
        handler: @escaping @Sendable (AutoLearnPasteToken, AutoLearnObservedEvent) -> Void
    ) {
        stop()

        let generation = UUID()
        withLock {
            state.generation = generation
            state.runLoop = nil
            state.shouldRun = true
        }

        let thread = Thread { [weak self] in
            self?.run(
                processID: processID,
                targetElement: targetElement,
                token: token,
                generation: generation,
                handler: handler
            )
        }
        thread.name = "VoiceInk Auto Learn Focus Observer"
        thread.qualityOfService = .utility
        thread.start()
    }

    func stop() {
        let runLoop = withLock { () -> CFRunLoop? in
            state.generation = nil
            state.shouldRun = false
            let runLoop = state.runLoop
            state.runLoop = nil
            return runLoop
        }

        if let runLoop {
            CFRunLoopStop(runLoop)
            CFRunLoopWakeUp(runLoop)
        }
    }

    deinit {
        stop()
    }

    private func run(
        processID: pid_t,
        targetElement: AXUIElement,
        token: AutoLearnPasteToken,
        generation: UUID,
        handler: @escaping @Sendable (AutoLearnPasteToken, AutoLearnObservedEvent) -> Void
    ) {
        autoreleasepool {
            let appElement = AXUIElementCreateApplication(processID)
            AXUIElementSetMessagingTimeout(appElement, AutoLearnLimits.accessibilityTimeoutSeconds)

            var observer: AXObserver?
            guard AXObserverCreate(processID, autoLearnFocusCallback, &observer) == .success,
                let observer
            else {
                clearState(for: generation)
                return
            }

            let bridge = AutoLearnFocusCallbackBridge(token: token, handler: handler)
            let refcon = Unmanaged.passRetained(bridge).toOpaque()
            let requestedNotifications = [
                kAXFocusedUIElementChangedNotification as String,
                kAXFocusedWindowChangedNotification as String,
                kAXApplicationDeactivatedNotification as String,
            ]
            var registeredNotifications: [String] = []

            for notification in requestedNotifications {
                if AXObserverAddNotification(observer, appElement, notification as CFString, refcon) == .success {
                    registeredNotifications.append(notification)
                }
            }

            let observesValue = AXObserverAddNotification(
                observer, targetElement, kAXValueChangedNotification as CFString, refcon) == .success

            guard !registeredNotifications.isEmpty || observesValue else {
                Unmanaged<AutoLearnFocusCallbackBridge>.fromOpaque(refcon).release()
                clearState(for: generation)
                return
            }

            let runLoop = CFRunLoopGetCurrent()
            let source = AXObserverGetRunLoopSource(observer)
            CFRunLoopAddSource(runLoop, source, .defaultMode)

            // Listen-only: keystrokes are never delayed or changed.
            let commitTap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
                callback: autoLearnCommitKeyCallback, userInfo: refcon)
            let commitSource = commitTap.flatMap { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0, 0) }
            if let commitSource { CFRunLoopAddSource(runLoop, commitSource, .defaultMode) }
            func removeSources() {
                CFRunLoopRemoveSource(runLoop, source, .defaultMode)
                if let commitSource { CFRunLoopRemoveSource(runLoop, commitSource, .defaultMode) }
                if let commitTap { CFMachPortInvalidate(commitTap) }
                for notification in registeredNotifications {
                    AXObserverRemoveNotification(observer, appElement, notification as CFString)
                }
                if observesValue {
                    AXObserverRemoveNotification(observer, targetElement, kAXValueChangedNotification as CFString)
                }
            }

            let shouldRun = withLock { () -> Bool in
                guard state.shouldRun, state.generation == generation else { return false }
                state.runLoop = runLoop
                return true
            }
            guard shouldRun else {
                removeSources()
                Unmanaged<AutoLearnFocusCallbackBridge>.fromOpaque(refcon).release()
                clearState(for: generation)
                return
            }

            // Bounded slices catch `stop()` calls that arrive just before the
            // run loop starts and would otherwise be lost.
            var isRunning = true
            while isRunning {
                CFRunLoopRunInMode(.defaultMode, 0.25, true)
                isRunning = withLock { state.shouldRun && state.generation == generation }
            }

            removeSources()
            Unmanaged<AutoLearnFocusCallbackBridge>.fromOpaque(refcon).release()
            clearState(for: generation)
        }
    }

    private func clearState(for generation: UUID) {
        withLock {
            guard state.generation == generation else { return }
            state.generation = nil
            state.runLoop = nil
            state.shouldRun = false
        }
    }

    private func withLock<T>(_ operation: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return operation()
    }
}

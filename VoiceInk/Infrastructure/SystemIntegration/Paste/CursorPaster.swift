import AppKit
import Carbon
import Foundation
import os

class CursorPaster {
    private typealias ClipboardItemSnapshot = [(NSPasteboard.PasteboardType, Data)]
    private typealias ClipboardSnapshot = [ClipboardItemSnapshot]
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "CursorPaster")

    enum PasteResult: Equatable {
        case commandPosted
        case commandNotPosted
        case commandPartiallyPosted
        /// Command-V was posted, but the app never read the text.
        case commandNotReceived

        var didPostPasteCommand: Bool {
            self == .commandPosted
        }
    }

    struct PasteOutcome {
        let result: PasteResult
        let autoLearnGeneration: UInt64?
    }

    private static let prePasteDelay: TimeInterval = 0.05
    private static let pasteShortcutEventDelay: TimeInterval = 0.01
    private static let minimumClipboardRestoreDelay: TimeInterval = 0.25
    // How long a failed paste keeps watching for a late read.
    private static let lateReadWindow: TimeInterval = 3.0
    private static let clipboardPollInterval: TimeInterval = 0.05

    @MainActor
    private static var pasteQueueTask: Task<Void, Never>?
    @MainActor
    private static var pasteRequestCount = 0
    private static let textContextReader = PasteTextContextReader()

    static func pasteAtCursor(_ text: String) {
        Task {
            let pasteTask = await MainActor.run {
                startPasteAtCursor(text)
            }
            _ = await pasteTask.value
        }
    }

    @MainActor
    @discardableResult
    static func startPasteAtCursor(_ text: String, sendKey: FinishAndSendKey = .none) -> Task<PasteOutcome, Never> {
        let requestedAt = ProcessInfo.processInfo.systemUptime
        pasteRequestCount += 1
        let requestNumber = pasteRequestCount
        let previousPasteTask = pasteQueueTask
        let sessionTask = Task { @MainActor in
            await previousPasteTask?.value
            return await performPasteSession(
                text, sendKey: sendKey, requestedAt: requestedAt, requestNumber: requestNumber)
        }

        pasteQueueTask = Task { @MainActor in
            let session = await sessionTask.value
            await session.clipboardRestoreTask?.value
        }

        return Task { @MainActor in
            let session = await sessionTask.value
            return session.outcome
        }
    }

    @MainActor
    private static func performPasteSession(
        _ text: String, sendKey: FinishAndSendKey, requestedAt: TimeInterval, requestNumber: Int
    ) async -> (
        outcome: PasteOutcome, clipboardRestoreTask: Task<Void, Never>?
    ) {
        let startedAt = ProcessInfo.processInfo.systemUptime
        let queueWaitMs = elapsedMilliseconds(since: requestedAt)
        let sessionID = UUID().uuidString
        let method = PasteMethod.current()
        // Every paste method sends keystrokes, which macOS drops without full control access.
        // Check before touching the clipboard so a refused paste leaves it unchanged.
        guard ControlPermission.isGranted else {
            logger.error("Paste skipped: no full control permission id=\(sessionID, privacy: .public) controlPermission=\(ControlPermission.diagnosticValue, privacy: .public)")
            showControlPermissionNotice()
            return (PasteOutcome(result: .commandNotPosted, autoLearnGeneration: nil), nil)
        }
        let originalText = method.usesClipboard ? text : DirectTextTyper.normalizedText(text)
        var textToDeliver = originalText
        let smartPunctuation = UserDefaults.standard.bool(forKey: SmartPunctuation.settingsKey)
        let pasteboard: NSPasteboard? = method.usesClipboard ? NSPasteboard.general : nil
        if smartPunctuation {
            // Settle focus before reading, rather than retaining context across the paste delay.
            if method.usesClipboard || method == .remoteTyping { await wait(prePasteDelay) }
            if let processID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                let snapshot = await textContextReader.read(processID: processID) {
                let adjusted = SmartPunctuation.adjusted(originalText, context: snapshot.context)
                if adjusted != originalText {
                    let current = await textContextReader.read(processID: processID)
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier == processID,
                        PasteTextContextReader.matches(snapshot, current) {
                        textToDeliver = adjusted
                    }
                }
            }
        }
        let shouldRestoreClipboard = pasteboard != nil
            && UserDefaults.standard.bool(forKey: "restoreClipboardAfterPaste")
        let savedContents: ClipboardSnapshot
        let readWatcher: PasteReadWatcher?
        if let pasteboard {
            savedContents = shouldRestoreClipboard ? snapshotClipboard(from: pasteboard) : []

            let watcher = PasteReadWatcher(text: textToDeliver)
            guard
                watcher.write(
                    to: pasteboard,
                    transient: shouldRestoreClipboard,
                    sessionID: shouldRestoreClipboard ? sessionID : nil
                )
            else {
                logger.error("Failed to prepare clipboard for paste id=\(sessionID, privacy: .public)")
                return (PasteOutcome(result: .commandNotPosted, autoLearnGeneration: nil), nil)
            }
            readWatcher = watcher

            if !smartPunctuation { await wait(prePasteDelay) }
        } else {
            savedContents = []
            readWatcher = nil
            if method == .remoteTyping && !smartPunctuation { await wait(prePasteDelay) }
        }

        let application = NSWorkspace.shared.frontmostApplication
        let appIdentifier = application?.bundleIdentifier ?? "unknown"
        let delivery = resolvedDelivery(for: method, bundleIdentifier: application?.bundleIdentifier, text: &textToDeliver)
        let focusDiagnostics = PasteFocusDiagnostics(sessionID: sessionID)
        focusDiagnostics.captureAroundPaste(processID: application?.processIdentifier, appIdentifier: appIdentifier)
        readWatcher?.commandWillPost()
        var pasteResult: PasteResult
        let deliveryName: String
        switch delivery {
        case .method(let deliveryMethod):
            deliveryName = deliveryMethod.rawValue
            pasteResult = await deliverText(textToDeliver, method: deliveryMethod, sendKey: sendKey, sessionID: sessionID)
        case .localCharacters:
            deliveryName = "localCharacters"
            pasteResult = await characterwiseResult(textToDeliver)
        }
        focusDiagnostics.captureAfterPaste(
            commandPosted: pasteResult.didPostPasteCommand,
            commandProcessID: application?.processIdentifier
        )
        var pasteRead = "not-checked"
        var verdictMs = 0
        if let readWatcher, pasteResult.didPostPasteCommand {
            let verdictStartedAt = ProcessInfo.processInfo.systemUptime
            let verdict = await readWatcher.waitForVerdict(processID: application?.processIdentifier)
            verdictMs = elapsedMilliseconds(since: verdictStartedAt)
            pasteRead = verdict.rawValue
            if verdict == .notRead || verdict == .appNotResponding {
                pasteResult = .commandNotReceived
            }
        }
        logger.notice(
            "Paste id=\(sessionID, privacy: .public) app=\(appIdentifier, privacy: .public) method=\(method.rawValue, privacy: .public) delivery=\(deliveryName, privacy: .public) commandPosted=\(pasteResult.didPostPasteCommand, privacy: .public) pasteRead=\(pasteRead, privacy: .public) verdictMs=\(verdictMs, privacy: .public) queueMs=\(queueWaitMs, privacy: .public) elapsedMs=\(elapsedMilliseconds(since: startedAt), privacy: .public)"
        )
        let keptOnClipboard = readWatcher != nil && !pasteResult.didPostPasteCommand
        let autoLearnGeneration: UInt64?
        if AutoLearnSettings.isEnabled {
            autoLearnGeneration = await AutoLearnService.shared.pasteDidFinish(
                text: textToDeliver,
                processID: application?.processIdentifier,
                commandPosted: pasteResult.didPostPasteCommand
            )
        } else {
            autoLearnGeneration = nil
        }
        let clipboardRestoreTask: Task<Void, Never>?
        if keptOnClipboard, let pasteboard, let readWatcher {
            clipboardRestoreTask = keepTextOnClipboard(
                textToDeliver,
                watcher: readWatcher,
                savedContents: savedContents,
                shouldRestoreClipboard: shouldRestoreClipboard,
                sessionID: sessionID,
                requestNumber: requestNumber,
                on: pasteboard
            )
        } else if shouldRestoreClipboard, let pasteboard, let readWatcher {
            clipboardRestoreTask = scheduleClipboardRestore(
                savedContents,
                expectedChangeCount: readWatcher.writtenChangeCount,
                sessionID: sessionID,
                requestNumber: requestNumber,
                on: pasteboard
            )
        } else {
            clipboardRestoreTask = nil
        }

        return (
            PasteOutcome(result: pasteResult, autoLearnGeneration: autoLearnGeneration),
            clipboardRestoreTask
        )
    }

    private static func snapshotClipboard(from pasteboard: NSPasteboard) -> ClipboardSnapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                if let data = item.data(forType: type) {
                    return (type, data)
                }
                return nil
            }
        }
    }

    private enum Delivery {
        case method(PasteMethod)
        /// One Unicode character at a time. A 20-character chunk can be inserted
        /// before the caret moves, which splices later text into an earlier word.
        case localCharacters
    }

    /// Remote Desktop Typing keeps hardware keys for remote viewers.
    @MainActor
    private static func resolvedDelivery(
        for method: PasteMethod, bundleIdentifier: String?, text: inout String
    ) -> Delivery {
        guard method == .remoteTyping else { return .method(method) }
        guard RemoteTextTyper.needsHardwareKeys(bundleIdentifier: bundleIdentifier) else {
            return .localCharacters
        }
        if let prepared = RemoteTextTyper.textForTyping(text) {
            // Auto Learn should observe what was actually typed, while history
            // keeps the original transcript unchanged.
            text = prepared
            return .method(.remoteTyping)
        }
        return .localCharacters
    }

    @MainActor
    private static func characterwiseResult(_ text: String) async -> PasteResult {
        switch await DirectTextTyper.typeCharacterwise(text) {
        case .posted: return .commandPosted
        case .notPosted: return .commandNotPosted
        case .partiallyPosted: return .commandPartiallyPosted
        }
    }

    @MainActor
    private static func deliverText(
        _ text: String, method: PasteMethod, sendKey: FinishAndSendKey, sessionID: String
    ) async -> PasteResult {
        switch method {
        case .appleScript:
            return pasteUsingAppleScript(sessionID: sessionID) ? .commandPosted : .commandNotPosted
        case .standard:
            return await pasteFromClipboard(sessionID: sessionID)
        case .remoteTyping:
            switch await RemoteTextTyper.type(text, sendKey: sendKey) {
            case .posted:
                return .commandPosted
            case .notPosted:
                if !text.isEmpty {
                    NotificationManager.shared.showNotification(
                        title: String(localized: "Remote typing could not start. Check Accessibility access and keyboard layout."),
                        type: .error
                    )
                }
                return .commandNotPosted
            case .unsupportedCharacters:
                NotificationManager.shared.showNotification(
                    title: String(localized: "Remote typing could not find any characters it can type."),
                    type: .error
                )
                return .commandNotPosted
            case .partiallyPosted:
                NotificationManager.shared.showNotification(
                    title: String(localized: "Remote typing was interrupted. Check the destination before retrying."),
                    type: .error
                )
                return .commandPartiallyPosted
            }
        case .directTyping:
            // Never retry partial typing: a retry could duplicate text.
            let result: PasteResult
            switch await DirectTextTyper.type(text) {
            case .posted: result = .commandPosted
            case .notPosted: result = .commandNotPosted
            case .partiallyPosted: result = .commandPartiallyPosted
            }
            return result
        }
    }

    @MainActor
    private static func scheduleClipboardRestore(
        _ savedContents: ClipboardSnapshot,
        expectedChangeCount: Int?,
        sessionID: String,
        requestNumber: Int,
        on pasteboard: NSPasteboard
    ) -> Task<Void, Never> {
        let delay = min(
            max(
                UserDefaults.standard.double(forKey: "clipboardRestoreDelay"),
                minimumClipboardRestoreDelay
            ),
            5.0
        )
        let startedAt = ProcessInfo.processInfo.systemUptime
        return Task { @MainActor in
            // Restore early if another paste is waiting.
            while ProcessInfo.processInfo.systemUptime - startedAt < delay {
                if pasteRequestCount != requestNumber,
                    ProcessInfo.processInfo.systemUptime - startedAt >= minimumClipboardRestoreDelay {
                    break
                }
                await wait(clipboardPollInterval)
            }
            guard pasteboardStillOwnedByPasteSession(pasteboard, expectedChangeCount: expectedChangeCount, sessionID: sessionID)
            else {
                logger.notice("Clipboard restore skipped: clipboard changed id=\(sessionID, privacy: .public)")
                return
            }
            pasteboard.clearContents()
            if !savedContents.isEmpty, !pasteboard.writeObjects(pasteboardItems(from: savedContents)) {
                logger.error("Clipboard restore failed id=\(sessionID, privacy: .public)")
                return
            }
            logger.notice("Clipboard restored id=\(sessionID, privacy: .public)")
        }
    }

    // Reading `.string` here would answer our own promise, so compare change counts.
    private static func pasteboardStillOwnedByPasteSession(
        _ pasteboard: NSPasteboard,
        expectedChangeCount: Int?,
        sessionID: String
    ) -> Bool {
        pasteboard.changeCount == expectedChangeCount
            && pasteboard.string(forType: ClipboardManager.pasteSessionType) == sessionID
    }

    /// Shows "Copied to clipboard". If the app reads the text late, takes the notice
    /// back and restores like a normal paste; otherwise replaces the promise with a
    /// normal clipboard entry.
    @MainActor
    private static func keepTextOnClipboard(
        _ text: String,
        watcher: PasteReadWatcher,
        savedContents: ClipboardSnapshot,
        shouldRestoreClipboard: Bool,
        sessionID: String,
        requestNumber: Int,
        on pasteboard: NSPasteboard
    ) -> Task<Void, Never> {
        let noticeID = NotificationManager.shared.showNotification(
            title: String(localized: "Copied to clipboard"),
            type: .copied,
            duration: 4.0
        )
        let startedAt = ProcessInfo.processInfo.systemUptime
        return Task { @MainActor in
            // Checks run after every wait, so nothing is replaced once the clipboard changes.
            while true {
                guard pasteboard.changeCount == watcher.writtenChangeCount else {
                    logger.notice("Paste not received; clipboard changed since id=\(sessionID, privacy: .public)")
                    return
                }
                if watcher.wasReadAfterCommand {
                    NotificationManager.shared.dismissNotification(ifCurrent: noticeID)
                    logger.notice("Paste read late id=\(sessionID, privacy: .public) afterMs=\(elapsedMilliseconds(since: startedAt), privacy: .public)")
                    if shouldRestoreClipboard {
                        await scheduleClipboardRestore(
                            savedContents,
                            expectedChangeCount: watcher.writtenChangeCount,
                            sessionID: sessionID,
                            requestNumber: requestNumber,
                            on: pasteboard
                        ).value
                    }
                    return
                }
                if pasteRequestCount != requestNumber
                    || ProcessInfo.processInfo.systemUptime - startedAt >= lateReadWindow {
                    break
                }
                await wait(clipboardPollInterval)
            }
            let copied = ClipboardManager.copyToClipboard(text)
            logger.notice("Paste not received; kept text on clipboard id=\(sessionID, privacy: .public) copied=\(copied, privacy: .public)")
        }
    }

    private static func pasteboardItems(from snapshot: ClipboardSnapshot) -> [NSPasteboardItem] {
        snapshot.map { itemSnapshot in
            let item = NSPasteboardItem()
            for (type, data) in itemSnapshot {
                item.setData(data, forType: type)
            }
            return item
        }
    }

    // MARK: - AppleScript paste

    // "X – QWERTY ⌘" layouts remap to QWERTY when Command is held, so keystroke "v" resolves
    // the wrong key code. key code 9 (physical V) bypasses layout translation for those layouts.
    private static func makeScript(_ source: String) -> NSAppleScript? {
        let script = NSAppleScript(source: source)
        var error: NSDictionary?
        script?.compileAndReturnError(&error)
        return script
    }

    private static let pasteScriptKeystroke = makeScript(
        "tell application \"System Events\" to keystroke \"v\" using command down")
    private static let pasteScriptKeyCode = makeScript(
        "tell application \"System Events\" to key code 9 using command down")

    @MainActor
    private static var layoutSwitchesToQWERTYOnCommand: Bool {
        let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let nameRef = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) else { return false }
        return (Unmanaged<CFString>.fromOpaque(nameRef).takeUnretainedValue() as String).hasSuffix("⌘")
    }

    @MainActor
    private static func pasteUsingAppleScript(sessionID: String) -> Bool {
        guard let script = layoutSwitchesToQWERTYOnCommand ? pasteScriptKeyCode : pasteScriptKeystroke else {
            logger.error("AppleScript paste script is unavailable id=\(sessionID, privacy: .public)")
            return false
        }

        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error {
            logger.error("AppleScript paste failed id=\(sessionID, privacy: .public): \(String(describing: error), privacy: .public)")
        }
        return error == nil
    }

    // MARK: - CGEvent paste

    // Posts Cmd+V via CGEvent without modifying the active input source.
    @MainActor
    private static func pasteFromClipboard(sessionID: String) async -> PasteResult {
        guard AXIsProcessTrusted() else {
            logger.error("Accessibility permission is required to paste with simulated key events id=\(sessionID, privacy: .public)")
            return .commandNotPosted
        }

        let source = CGEventSource(stateID: .privateState)

        guard let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: true),
            let vDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
            let vUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false),
            let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: false)
        else {
            logger.error("Failed to create Cmd+V keyboard events id=\(sessionID, privacy: .public)")
            return .commandNotPosted
        }

        cmdDown.flags = .maskCommand
        vDown.flags = .maskCommand
        vUp.flags = .maskCommand
        cmdUp.flags = []

        cmdDown.post(tap: .cghidEventTap)
        await wait(pasteShortcutEventDelay)
        vDown.post(tap: .cghidEventTap)
        await wait(pasteShortcutEventDelay)
        vUp.post(tap: .cghidEventTap)
        await wait(pasteShortcutEventDelay)
        cmdUp.post(tap: .cghidEventTap)

        return .commandPosted
    }

    private static func elapsedMilliseconds(since start: TimeInterval) -> Int {
        Int((ProcessInfo.processInfo.systemUptime - start) * 1_000)
    }

    private static func wait(_ seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        let nanoseconds = UInt64(seconds * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanoseconds)
    }

    @MainActor
    private static func showControlPermissionNotice() {
        NotificationManager.shared.showNotification(
            title: ControlPermission.statusNote
                ?? String(localized: "Couldn't paste. Allow VoiceInk in \(ControlPermission.settingsName)."),
            type: .error,
            duration: 7.0,
            actionButton: (String(localized: "Open Settings"), ControlPermission.openSettings)
        )
    }

    // MARK: - Send Key

    static func performSendKey(_ key: FinishAndSendKey) {
        guard key.isEnabled else { return }
        guard ControlPermission.isGranted else { return }

        let source = CGEventSource(stateID: .privateState)
        let enterDown = CGEvent(keyboardEventSource: source, virtualKey: 0x24, keyDown: true)
        let enterUp = CGEvent(keyboardEventSource: source, virtualKey: 0x24, keyDown: false)

        switch key {
        case .none: return
        case .enter: break
        case .shiftEnter:
            enterDown?.flags = .maskShift
            enterUp?.flags = .maskShift
        case .commandEnter:
            enterDown?.flags = .maskCommand
            enterUp?.flags = .maskCommand
        }

        enterDown?.post(tap: .cghidEventTap)
        enterUp?.post(tap: .cghidEventTap)
    }
}

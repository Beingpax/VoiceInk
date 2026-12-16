import AppKit
import ApplicationServices
import Foundation
import os

struct FocusedFieldCaptureEnvironment: Sendable {
    var hasAccessibilityPermission: @MainActor @Sendable () -> Bool
    var frontmostProcessID: @MainActor @Sendable () -> pid_t?
    var currentProcessID: pid_t
    var readFieldText: @Sendable (pid_t) async -> String?
    var acquireWebAccessibility: @Sendable (pid_t) async -> Bool
    var releaseWebAccessibility: @Sendable (pid_t) async -> Void
    var sleepBeforeRetry: @Sendable () async -> Void

    static var live: Self {
        Self(
            hasAccessibilityPermission: { AXIsProcessTrusted() },
            frontmostProcessID: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            currentProcessID: ProcessInfo.processInfo.processIdentifier,
            readFieldText: { pid in
                await Task.detached(priority: .userInitiated) {
                    FocusedFieldAccessibility.read(processID: pid)
                }.value
            },
            acquireWebAccessibility: { pid in
                await Task.detached(priority: .userInitiated) {
                    FocusedFieldAccessibility.acquireWebAccessibility(processID: pid)
                }.value
            },
            releaseWebAccessibility: { pid in
                await Task.detached(priority: .userInitiated) {
                    FocusedFieldAccessibility.releaseWebAccessibility(processID: pid)
                }.value
            },
            sleepBeforeRetry: {
                try? await Task.sleep(for: .milliseconds(400))
            }
        )
    }
}

enum FocusedFieldService {
    static let maxLength = 6000
    private static let retryCount = 4

    static func fetchFocusedFieldText(
        retryOnMiss: Bool = true,
        environment: FocusedFieldCaptureEnvironment = .live
    ) async -> String? {
        guard await environment.hasAccessibilityPermission() else {
            return nil
        }

        guard let targetPID = await environment.frontmostProcessID(),
            targetPID != environment.currentProcessID
        else {
            return nil
        }

        if let text = normalizedFieldText(await environment.readFieldText(targetPID)) {
            return text
        }

        guard retryOnMiss, !Task.isCancelled else {
            return nil
        }

        let acquiredWebAccess = await environment.acquireWebAccessibility(targetPID)
        var capturedText: String?

        for _ in 0..<retryCount {
            await environment.sleepBeforeRetry()
            guard !Task.isCancelled else { break }
            guard await environment.frontmostProcessID() == targetPID else { break }
            if let text = normalizedFieldText(await environment.readFieldText(targetPID)) {
                if !Task.isCancelled, await environment.frontmostProcessID() == targetPID {
                    capturedText = text
                }
                break
            }
        }

        if acquiredWebAccess {
            await environment.releaseWebAccessibility(targetPID)
        }

        return capturedText
    }

    static func isProtectedField(role: String?, subrole: String?, isProtectedContent: Bool?) -> Bool {
        role == "AXSecureTextField"
            || subrole == (kAXSecureTextFieldSubrole as String)
            || isProtectedContent == true
    }

    static func normalizedFieldText(
        _ text: String?,
        selection: NSRange? = nil,
        maxLength: Int = FocusedFieldService.maxLength
    ) -> String? {
        guard let text, maxLength > 0 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        guard text.utf16.count > maxLength else {
            return trimmed
        }

        if let selection, selection.location != NSNotFound, selection.location >= 0 {
            let totalUTF16 = text.utf16.count
            let anchor = min(selection.location + max(0, selection.length), totalUTF16)
            let beforeBudget = (maxLength * 3) / 4
            let afterBudget = maxLength - beforeBudget

            var startUTF16 = max(0, anchor - beforeBudget)
            var endUTF16 = min(totalUTF16, anchor + afterBudget)
            let remaining = maxLength - (endUTF16 - startUTF16)
            if remaining > 0 {
                if startUTF16 > 0 {
                    startUTF16 = max(0, startUTF16 - remaining)
                } else {
                    endUTF16 = min(totalUTF16, endUTF16 + remaining)
                }
            }

            let utf16 = text.utf16
            let rawStart = utf16.index(utf16.startIndex, offsetBy: startUTF16)
            let rawEnd = utf16.index(utf16.startIndex, offsetBy: endUTF16)
            let startIndex = String.Index(rawStart, within: text) ?? text.startIndex
            let endIndex = String.Index(rawEnd, within: text) ?? text.endIndex
            if startIndex < endIndex {
                let slice = text[startIndex..<endIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                if !slice.isEmpty {
                    return slice
                }
            }
        }

        return String(trimmed.prefix(maxLength))
    }
}

private enum FocusedFieldAccessibility {
    private static let messagingTimeout: Float = 0.10
    private static let readBudget: TimeInterval = 0.35
    private static let manualAccessibilityAttribute = "AXManualAccessibility" as CFString

    static func read(processID: pid_t) -> String? {
        let reader = AccessibilityTextReader(
            messagingTimeout: messagingTimeout,
            fieldMessagingTimeout: messagingTimeout,
            readBudget: readBudget
        )
        let appElement = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        defer { reader.restoreWebAccessibility(processID: processID, appElement: appElement) }

        let readings = reader.focusedReadings(processID: processID, includeSystemFocus: true)
        for reading in readings {
            let role = AccessibilityFocusReader.stringAttribute(
                kAXRoleAttribute as CFString, from: reading.targetElement)
            let subrole = AccessibilityFocusReader.stringAttribute(
                kAXSubroleAttribute as CFString, from: reading.targetElement)
            let protectedContent = AccessibilityFocusReader.boolAttribute(
                "AXProtectedContent" as CFString, from: reading.targetElement)
            guard !FocusedFieldService.isProtectedField(
                role: role,
                subrole: subrole,
                isProtectedContent: protectedContent
            ) else {
                continue
            }
            if let normalized = FocusedFieldService.normalizedFieldText(
                reading.fieldText,
                selection: reading.selection
            ) {
                return normalized
            }
        }
        return nil
    }

    static func acquireWebAccessibility(processID: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        return AccessibilityWebAccess.shared.acquire(processID: processID) {
            var value: CFTypeRef?
            let readError = AXUIElementCopyAttributeValue(
                appElement, manualAccessibilityAttribute, &value)
            guard readError == .success else { return .failed(readError) }
            guard let previous = (value as? NSNumber)?.boolValue else { return .failed(.failure) }
            let writeError = AXUIElementSetAttributeValue(
                appElement, manualAccessibilityAttribute, kCFBooleanTrue)
            return writeError == .success ? .enabled(previous: previous) : .failed(writeError)
        }
    }

    static func releaseWebAccessibility(processID: pid_t) {
        let appElement = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        AccessibilityWebAccess.shared.release(processID: processID) { previous in
            _ = AXUIElementSetAttributeValue(
                appElement,
                manualAccessibilityAttribute,
                previous ? kCFBooleanTrue : kCFBooleanFalse
            )
        }
    }
}

import AppKit
import SwiftUI

/// Opens a System Settings pane and shows what to click next, one step at a time, until access is given.
@MainActor
final class PermissionGuideController {
    static let shared = PermissionGuideController()

    // Sheets change size while they open, so wait for them to stop before reading the step.
    private static let settleTime: Duration = .milliseconds(200)
    // The app list shows on its own for a moment between one sheet and the next.
    private static let listSettleTime: Duration = .milliseconds(500)
    private static let followInterval: Duration = .milliseconds(16)
    private static let idleInterval: Duration = .milliseconds(100)
    private static let timeLimit: Duration = .seconds(600)

    // Space around the circled button, and room outside the ring for its pulse.
    private static let ringMargin = CGSize(width: 10, height: 8)
    private static let pulseMargin: CGFloat = 8

    private let presentation = PermissionGuidePresentation()
    private lazy var cardPanel = PermissionGuidePanel(
        content: PermissionGuideRootView(
            presentation: presentation,
            onToggleReason: { [weak self] in self?.isShowingReason.toggle() },
            onClose: { [weak self] in self?.stop() }
        ))
    private lazy var ringPanel = PermissionGuidePanel(
        content: PermissionGuideHighlightRing().padding(Self.pulseMargin), passesClicksThrough: true)
    private var cardSize = CGSize.zero
    private var reasonHeight: CGFloat = 0
    private var isShowingReason = false
    private var task: Task<Void, Never>?
    private var returnApp: NSRunningApplication?

    private init() {}

    func start(for pane: PrivacySettingsPane) {
        stop()
        returnApp = NSWorkspace.shared.frontmostApplication
        if pane == .accessibility {
            ControlPermission.requestAccess()
        }
        pane.open()
        guard !pane.isAllowed else { return }
        task = Task { [weak self] in await self?.followSystemSettings(for: pane) }
    }

    func stop() {
        task?.cancel()
        task = nil
        hidePanels()
    }

    // MARK: - Following System Settings

    private func followSystemSettings(for pane: PrivacySettingsPane) async {
        let clock = ContinuousClock()
        let deadline = clock.now + Self.timeLimit
        var lastChange = clock.now
        var windows: [SystemSettingsWindow] = []
        var tracker = PermissionGuideStepTracker(
            usesOverride: pane == .accessibility && ControlPermission.usesProtectionOverride)
        var next: PermissionGuideStepTracker.NextStep?
        var hasSeenSettings = false
        var isBackAtList = false

        while !Task.isCancelled, clock.now < deadline {
            let latest = SystemSettingsWindow.visibleWindows()
            if latest != windows {
                // A window that opened, closed or grew starts a new step, so the old one goes right away.
                next = Self.haveOnlyMoved(from: windows, to: latest) ? next?.updated(from: latest) : nil
                isBackAtList = latest.count == 1 && (windows.count > 1 || isBackAtList)
                windows = latest
                lastChange = clock.now
            }
            hasSeenSettings = hasSeenSettings || !windows.isEmpty

            let quietTime = clock.now - lastChange
            let isSettled = quietTime > Self.settleTime
            if isSettled {
                if hasSeenSettings, !SystemSettingsWindow.isAppRunning { break }
                let isAllowed = pane.isAllowed
                // The other panes may still ask to reopen VoiceInk.
                if isAllowed, pane == .accessibility || windows.count <= 1 {
                    await showDoneAndReturn(from: pane, beside: windows.last)
                    return
                }
                if !isBackAtList || quietTime > Self.listSettleTime {
                    next = tracker.nextStep(
                        for: windows,
                        isAllowed: isAllowed,
                        hasLimitedAccess: tracker.usesOverride && ControlPermission.status == .chosenAppsOnly
                    )
                }
            }

            showStep(next, for: pane)
            try? await Task.sleep(for: isSettled ? Self.idleInterval : Self.followInterval)
        }

        if !Task.isCancelled {
            stop()
        }
    }

    private static func haveOnlyMoved(from old: [SystemSettingsWindow], to new: [SystemSettingsWindow]) -> Bool {
        old.elementsEqual(new) { $0.id == $1.id && $0.frame.size == $1.frame.size }
    }

    /// Shows that it worked, then goes back to the app people started from.
    private func showDoneAndReturn(from pane: PrivacySettingsPane, beside window: SystemSettingsWindow?) async {
        if let window {
            showStep(PermissionGuideStepTracker.NextStep(step: .done, window: window), for: pane)
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
        }

        let shouldReturn = SystemSettingsWindow.isAppInFront
        stop()
        guard shouldReturn else { return }
        if returnApp == NSRunningApplication.current {
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else {
            returnApp?.activate()
        }
    }

    // MARK: - Card and ring

    private func showStep(_ next: PermissionGuideStepTracker.NextStep?, for pane: PrivacySettingsPane) {
        guard let next, let screen = Self.screen(containing: next.window.frame) else {
            hidePanels()
            return
        }

        var model = PermissionGuideCard.Model(instruction: PermissionGuideInstruction(step: next.step, pane: pane))
        if !cardPanel.isShown || model.instruction != presentation.model?.instruction {
            isShowingReason = false
            cardSize = Self.measuredSize(of: model)
            model.isShowingReason = true
            reasonHeight = Self.measuredSize(of: model).height - cardSize.height
            announceForVoiceOver(model.instruction)
        }
        model.isShowingReason = isShowingReason

        let window = next.window.frame
        let placement = PermissionGuideLayout.placement(
            forCard: cardSize,
            extraHeight: isShowingReason ? reasonHeight : 0,
            beside: window,
            pointingAt: next.step.pointerTargetY(in: window),
            prefers: next.step.preferredSide,
            in: screen.visibleFrame
        )
        model.pointer = placement.pointer
        if model != presentation.model {
            presentation.model = model
        }
        cardPanel.show(at: placement.frame)

        if let button = next.step.buttonFrame(in: window) {
            ringPanel.show(
                at: button.insetBy(
                    dx: -Self.ringMargin.width - Self.pulseMargin,
                    dy: -Self.ringMargin.height - Self.pulseMargin
                ))
        } else {
            ringPanel.hide()
        }
    }

    private static func measuredSize(of model: PermissionGuideCard.Model) -> CGSize {
        NSHostingView(rootView: PermissionGuideCard(model: model, onClose: {})).fittingSize
    }

    private func hidePanels() {
        cardPanel.hide()
        ringPanel.hide()
    }

    private static func screen(containing frame: CGRect) -> NSScreen? {
        func visibleArea(_ screen: NSScreen) -> CGFloat {
            let overlap = screen.frame.intersection(frame)
            return overlap.width * overlap.height
        }
        return NSScreen.screens.max { visibleArea($0) < visibleArea($1) }
    }

    private func announceForVoiceOver(_ instruction: PermissionGuideInstruction) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: [instruction.title, instruction.detail].compactMap { $0 }.joined(separator: ". "),
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }
}

private extension PermissionGuideStepTracker.NextStep {
    /// The same step, with its window where it is now.
    func updated(from windows: [SystemSettingsWindow]) -> Self? {
        windows.first { $0.id == window.id }.map { Self(step: step, window: $0) }
    }
}

@MainActor
private final class PermissionGuidePresentation: ObservableObject {
    @Published var model: PermissionGuideCard.Model?
}

private struct PermissionGuideRootView: View {
    @ObservedObject var presentation: PermissionGuidePresentation
    let onToggleReason: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let model = presentation.model {
                PermissionGuideCard(model: model, onToggleReason: onToggleReason, onClose: onClose)
                    // Starts each step fresh, so nothing morphs between unrelated steps.
                    .id(model.instruction.step)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

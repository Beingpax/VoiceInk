import Foundation

/// Works out the next step from the windows System Settings has open.
struct PermissionGuideStepTracker {
    struct NextStep: Equatable {
        let step: PermissionGuideStep
        /// The window the step happens in.
        var window: SystemSettingsWindow
    }

    // Sizes on macOS 27.3 and 27.4.
    private static let appChoiceWidth: CGFloat = 460
    private static let narrowestSheet: CGFloat = 340

    let usesOverride: Bool
    private var accessSheet: SystemSettingsWindow?
    private var hasLeftChooseApps = false

    init(usesOverride: Bool) {
        self.usesOverride = usesOverride
    }

    /// Nil when macOS is asking for something itself, such as a password.
    mutating func nextStep(for windows: [SystemSettingsWindow], isAllowed: Bool, hasLimitedAccess: Bool) -> NextStep? {
        let panes = windows.filter { $0.kind != .menu }
        guard let front = panes.first else { return nil }

        guard usesOverride else {
            if panes.count == 1 { return NextStep(step: .turnOnApp, window: front) }
            return isAllowed ? NextStep(step: .reopenApp, window: front) : nil
        }

        if panes.count == 1 {
            if let menu = windows.first, menu.kind == .menu {
                return NextStep(step: .pickAppInMenu, window: menu)
            }
            if hasLeftChooseApps { accessSheet = nil }
            let needsMore = hasLimitedAccess || hasLeftChooseApps
            return NextStep(step: needsMore ? .openAppDetails : .clickAddButton, window: front)
        }

        if front.kind == .picker {
            return panes.count == 2 ? NextStep(step: .pickAppInPicker, window: front) : nil
        }
        // The password sheet opens on top of the review and is much smaller.
        guard front.frame.width >= Self.narrowestSheet, panes.count == 2 || front.isTall else { return nil }
        return NextStep(step: step(forSheet: front), window: front)
    }

    private mutating func step(forSheet sheet: SystemSettingsWindow) -> PermissionGuideStep {
        let isNarrower = accessSheet.map { sheet.frame.width < $0.frame.width } ?? false
        if isNarrower || abs(sheet.frame.width - Self.appChoiceWidth) <= 1 {
            guard accessSheet != nil else { return .turnOnFullAccess }
            hasLeftChooseApps = true
            return .leaveChooseApps
        }

        if accessSheet?.id != sheet.id { accessSheet = sheet }
        // The review is the same sheet grown taller, or a tall one if the guide starts there.
        let hasGrown = accessSheet.map { sheet.frame.height > $0.frame.height * 1.2 } ?? false
        return hasGrown || sheet.isTall ? .confirmItems : .overrideProtections
    }
}

private extension SystemSettingsWindow {
    var isTall: Bool { frame.height > frame.width }
}

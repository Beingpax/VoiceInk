import Foundation

/// What the card says for one step.
struct PermissionGuideInstruction: Equatable {
    /// A drawing of the control to look for, when the real one can't be circled.
    enum Illustration: Equatable {
        case addButton
        case app
        case appDetails
        case appSwitch
        case reviewItem
        case fullAccessSwitch
    }

    let step: PermissionGuideStep
    let title: String
    var detail: String?
    var illustration: Illustration?
    /// Opens under "Why is this needed?".
    var reason: PermissionReason?

    init(step: PermissionGuideStep, pane: PrivacySettingsPane) {
        self.step = step
        switch step {
        case .clickAddButton:
            title = String(localized: "Click + below the app list")
            detail = String(localized: "Scroll down if you don't see it.")
            illustration = .addButton
        case .pickAppInMenu:
            title = String(localized: "Pick VoiceInk")
            detail = String(localized: "Not there? Click \(SystemSettingsLabel.chooseApp.text)")
            illustration = .app
        case .pickAppInPicker:
            title = String(localized: "Pick VoiceInk, then click \(SystemSettingsLabel.add.text)")
            illustration = .app
        case .overrideProtections:
            title = String(localized: "Click \(SystemSettingsLabel.overrideProtections.text)")
            detail = String(localized: "This lets VoiceInk work in all your apps.")
        case .confirmItems:
            title = String(localized: "Click \(SystemSettingsLabel.confirmItem.text) on every item")
            detail = String(localized: "Scroll down to find them all, then click the circled button.")
            illustration = .reviewItem
        case .leaveChooseApps:
            title = String(localized: "Click \(SystemSettingsLabel.done.text)")
            detail = String(localized: "\(SystemSettingsLabel.chooseApps.text) doesn't give VoiceInk enough access.")
        case .openAppDetails:
            title = String(localized: "Click ⓘ next to VoiceInk")
            detail = String(localized: "VoiceInk needs full access to work properly.")
            illustration = .appDetails
        case .turnOnFullAccess:
            title = String(localized: "Turn on full access")
            illustration = .fullAccessSwitch
        case .turnOnApp:
            title = String(localized: "Turn on VoiceInk")
            detail =
                pane == .accessibility ? String(localized: "If it isn't in the list, click + and pick it.") : nil
            illustration = .appSwitch
        case .reopenApp:
            title = String(localized: "Click \(SystemSettingsLabel.quitAndReopen.text)")
            detail = String(localized: "VoiceInk will open again right away.")
        case .done:
            title = String(localized: "You're all set")
        }

        switch step {
        // Clicking the card would close the menu.
        case .pickAppInMenu, .reopenApp, .done: break
        default: reason = PermissionReason(for: pane)
        }
    }
}

import Foundation

/// Steps for allowing a permission, matched to how the running macOS grants it.
struct OnboardingPermissionHelp: Equatable {
    let buttonTitle: String
    let title: String
    let steps: [String]
    var note: String? = nil
    /// Shown in red when the permission was given the wrong way.
    var fix: String? = nil

    /// Nil when macOS's own prompt is enough, e.g. the microphone before it was denied.
    static func help(
        for permission: OnboardingPermissionKind,
        status: OnboardingPermissionStatus
    ) -> OnboardingPermissionHelp? {
        switch permission {
        case .microphone:
            return status.requiresSettings ? microphone : nil
        case .accessibility:
            return ControlPermission.usesProtectionOverride ? protectionOverride : accessibility
        case .screenRecording:
            return isAtLeastMacOS27_3 ? screenRecordingAddedByHand : screenRecording
        }
    }

    // macOS 27.3 stopped prompting for Screen Recording, so VoiceInk is added with +.
    private static var isAtLeastMacOS27_3: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    }

    private static var microphone: OnboardingPermissionHelp {
        OnboardingPermissionHelp(
            buttonTitle: String(localized: "How to allow Microphone"),
            title: String(localized: "How to allow Microphone"),
            steps: [
                String(localized: "Click Open Settings."),
                String(localized: "Turn on VoiceInk in the Microphone list."),
                String(localized: "Come back to VoiceInk."),
            ],
            note: String(localized: "macOS asks only once, so after Don't Allow it has to be turned on in Settings.")
        )
    }

    /// macOS 26 and earlier (Accessibility) and macOS 27.0 to 27.2 (Device Control and Data Access).
    private static var accessibility: OnboardingPermissionHelp {
        let name = ControlPermission.settingsName
        return OnboardingPermissionHelp(
            buttonTitle: String(localized: "How to allow \(name)"),
            title: String(localized: "How to allow \(name)"),
            steps: [
                String(localized: "Click Allow, then Open System Settings when macOS asks."),
                String(localized: "Turn on VoiceInk in the \(name) list."),
                String(localized: "If VoiceInk isn't in the list, click + and pick it."),
                String(localized: "Confirm with your password or Touch ID if asked."),
            ]
        )
    }

    /// macOS 27.3 and later: no prompt, and only Override System Protections counts.
    private static var protectionOverride: OnboardingPermissionHelp {
        OnboardingPermissionHelp(
            buttonTitle: String(localized: "How to allow \(ControlPermission.settingsName)"),
            title: String(localized: "How to allow VoiceInk"),
            steps: [
                String(localized: "Click Open Settings."),
                String(localized: "Scroll down, click +, and select VoiceInk."),
                String(localized: "Choose Override System Protections, not Choose Apps."),
                String(
                    localized:
                        "Click each OK, then Allow System & App Protection Override, and confirm with your password."),
            ],
            note: String(
                localized: "This is the same permission VoiceInk used before. macOS now shows it differently."),
            fix: ControlPermission.status == .chosenAppsOnly
                ? String(
                    localized:
                        "Added with Choose Apps? Click ⓘ next to VoiceInk and turn on Control Your Entire Mac and All Apps."
                )
                : nil
        )
    }

    /// macOS 15 to 27.2, where macOS prompts and lists VoiceInk itself.
    private static var screenRecording: OnboardingPermissionHelp {
        OnboardingPermissionHelp(
            buttonTitle: String(localized: "How to allow Screen Recording"),
            title: String(localized: "How to allow Screen Recording"),
            steps: [
                String(localized: "Click Allow, then Open System Settings when macOS asks."),
                String(localized: "Turn on VoiceInk in the Screen & System Audio Recording list."),
                String(localized: "Click Quit & Reopen when macOS asks."),
            ],
            note: String(localized: "Screen Recording is optional. You can skip it and turn it on later.")
        )
    }

    private static var screenRecordingAddedByHand: OnboardingPermissionHelp {
        OnboardingPermissionHelp(
            buttonTitle: String(localized: "How to allow Screen Recording"),
            title: String(localized: "How to allow Screen Recording"),
            steps: [
                String(localized: "Click Allow. System Settings opens."),
                String(localized: "If VoiceInk isn't in the list, click + at the bottom and pick it."),
                String(localized: "Make sure VoiceInk is turned on."),
                String(localized: "Quit VoiceInk and open it again."),
            ],
            note: String(localized: "macOS 27.3 doesn't ask for this permission, so VoiceInk is added by hand.")
        )
    }
}

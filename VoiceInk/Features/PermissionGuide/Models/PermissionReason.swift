import Foundation

/// Why VoiceInk asks for a permission. Keep every line true to the code.
struct PermissionReason: Equatable {
    let uses: [String]
    /// Why macOS lists more than VoiceInk uses.
    var groupingNote: String?
    var optionalNote: String?
    let cloudNote = String(localized: "Nothing goes to an AI service unless you choose a cloud model.")

    init(for pane: PrivacySettingsPane) {
        switch pane {
        case .microphone:
            uses = [String(localized: "Records your voice while you dictate.")]
        case .accessibility:
            uses = [
                String(localized: "Notices your shortcut in any app."),
                String(localized: "Pastes your words where you're typing."),
            ]
            // Only macOS 27.3 and later show the long list.
            if ControlPermission.usesProtectionOverride {
                groupingNote = String(
                    localized:
                        "macOS groups everything into one permission, so its list is longer than what VoiceInk uses. VoiceInk can't ask for less."
                )
            }
        case .screenRecording:
            uses = [String(localized: "Reads the text in the window you're using to help get names right.")]
            optionalNote = String(localized: "Screen Recording is optional. You can skip it and turn it on later.")
        }
    }
}

import Foundation

/// Names exactly as System Settings shows them, in the language System Settings uses,
/// which can differ from VoiceInk's own. The raw values are Apple's string keys.
enum SystemSettingsLabel: String {
    case overridePane = "ACCESSIBILITY"
    case overrideProtections = "ACCESSIBILITY_ADD_BYPASS"
    case chooseApps = "ACCESSIBILITY_ADD_CHOOSE_APPS"
    case chooseApp = "ACCESSIBILITY_ADD_MENU_CHOOSE_APP"
    case add = "APP_PICKER_ADD"
    case done = "DONE"
    case confirmItem = "BYPASS_APPROVAL_OK"
    case allowOverride = "ACCESSIBILITY_BYPASS_ALLOW"
    case controlEntireMac = "ACCESSIBILITY_DESTINATIONS_GLOBAL_SWITCH"
    case quitAndReopen = "QUIT_APP"

    var text: String {
        guard let bundle = Self.bundle else { return fallback }
        if #available(macOS 15.4, *) {
            return bundle.localizedString(
                forKey: rawValue, value: fallback, table: nil, localizations: Self.languages)
        }
        return bundle.localizedString(forKey: rawValue, value: fallback, table: nil)
    }

    // For when a macOS update drops one of the keys.
    private var fallback: String {
        switch self {
        case .overridePane: return String(localized: "System & App Protection Override")
        case .overrideProtections: return String(localized: "Override System Protections")
        case .chooseApps: return String(localized: "Choose Apps")
        case .chooseApp: return String(localized: "Choose App…")
        case .add: return String(localized: "Add")
        case .done: return String(localized: "Done")
        case .confirmItem: return String(localized: "OK")
        case .allowOverride: return String(localized: "Allow System & App Protection Override")
        case .controlEntireMac: return String(localized: "Control Your Entire Mac and All Apps")
        case .quitAndReopen: return String(localized: "Quit & Reopen")
        }
    }

    /// Where Privacy & Security lives. It runs as a separate process inside System Settings.
    static let privacyPanePath = "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex"

    static var isRightToLeft: Bool {
        languages.first?.characterDirection == .rightToLeft
    }

    private static let bundle = Bundle(path: privacyPanePath)

    // The global domain, because VoiceInk's language setting overrides `Locale.preferredLanguages`.
    private static let languages: [Locale.Language] = {
        let globalDefaults = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let codes = globalDefaults?["AppleLanguages"] as? [String] ?? Locale.preferredLanguages
        return codes.map { Locale.Language(identifier: $0) }
    }()
}

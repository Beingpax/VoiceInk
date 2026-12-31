import Foundation

enum EnhancementRequestSettings {
    static let timeoutKey = "EnhancementTimeoutSeconds"
    static let retryOnTimeoutKey = "EnhancementRetryOnTimeout"
    static let defaultTimeoutSeconds = 7
    static let defaultRetryOnTimeout = true

    /// Enhancing a long recording takes minutes, so the list goes as far as the one for cloud transcription.
    static let timeoutOptions = [3, 5, 7, 10, 15, 20, 30, 40, 50, 60, 120, 300, 600, 1_200, 1_800]

    static func title(forTimeout seconds: Int) -> String {
        switch seconds {
        case 120: return String(localized: "2 minutes")
        case 300: return String(localized: "5 minutes")
        case 600: return String(localized: "10 minutes")
        case 1_200: return String(localized: "20 minutes")
        case 1_800: return String(localized: "30 minutes")
        default: return String(format: String(localized: "%d seconds"), seconds)
        }
    }

    static var timeout: TimeInterval {
        let configuredTimeout = UserDefaults.standard.integer(forKey: timeoutKey)
        return TimeInterval(configuredTimeout > 0 ? configuredTimeout : defaultTimeoutSeconds)
    }

    static var retryOnTimeout: Bool {
        guard UserDefaults.standard.object(forKey: retryOnTimeoutKey) != nil else {
            return defaultRetryOnTimeout
        }
        return UserDefaults.standard.bool(forKey: retryOnTimeoutKey)
    }
}

import Foundation

enum OnboardingV2Migration {
    private static let legacyCompletedKey = "hasCompletedOnboarding"
    static let completedKey = OnboardingSettings.completedV2Key
    private static let preparedKey = OnboardingSettings.preparedV2Key
    private static let legacyModeConfigurationsKey = "powerModeConfigurationsV2"
    private static let modeConfigurationsKey = "modeConfigurationsV2"
    private static let activeConfigurationIdKey = "activeConfigurationId"

    static func prepareIfNeeded(storeDirectory: URL, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: completedKey),
            !defaults.bool(forKey: preparedKey)
        else {
            return
        }

        let profileKeys = [
            legacyCompletedKey, legacyModeConfigurationsKey, modeConfigurationsKey, activeConfigurationIdKey,
        ]
        let hasSavedPreferences = profileKeys.contains { defaults.object(forKey: $0) != nil }
        let hasSavedStore = ["default.store", "dictionary.store"].contains {
            FileManager.default.fileExists(atPath: storeDirectory.appendingPathComponent($0).path)
        }

        if !hasSavedPreferences && !hasSavedStore {
            clearModeStorage(defaults: defaults)
            OnboardingStorageKeys.onboardingKeys.forEach {
                defaults.removeObject(forKey: $0)
            }
        }
        defaults.set(true, forKey: preparedKey)
    }

    private static func clearModeStorage(defaults: UserDefaults) {
        for id in StarterModeCatalog.ids {
            ShortcutStore.removeShortcutStorage(for: .mode(id))
            removeLegacyPowerModeShortcutStorage(for: id, defaults: defaults)
        }
    }

    private static func removeLegacyPowerModeShortcutStorage(for id: UUID, defaults: UserDefaults) {
        let key = "Shortcut_powerMode_\(id.uuidString)"
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: "\(key)_cleared")
    }
}

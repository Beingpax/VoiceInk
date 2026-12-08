import Foundation
import Testing
@testable import VoiceInk

struct OnboardingV2MigrationTests {
    @Test(arguments: [
        "hasCompletedOnboarding", "modeConfigurationsV2", "powerModeConfigurationsV2",
        "default.store", "dictionary.store", "activeConfigurationId",
    ])
    func existingProfileKeepsPreferences(evidence: String) throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }

        let modeID = try #require(StarterModeCatalog.ids.first)
        let shortcutKey = "Shortcut_powerMode_\(modeID.uuidString)"
        let activeMode = UUID().uuidString
        defaults.set("saved shortcut", forKey: shortcutKey)
        defaults.set("saved stage", forKey: OnboardingStorageKeys.stage)

        let savedModes = Data([1, 2, 3])
        switch evidence {
        case "default.store", "dictionary.store":
            try Data().write(to: directory.appendingPathComponent(evidence))
        case "hasCompletedOnboarding":
            defaults.set(true, forKey: evidence)
        case "activeConfigurationId":
            defaults.set(activeMode, forKey: evidence)
        default:
            defaults.set(savedModes, forKey: evidence)
        }

        for _ in 0..<2 {
            OnboardingV2Migration.prepareIfNeeded(storeDirectory: directory, defaults: defaults)
        }

        #expect(defaults.string(forKey: shortcutKey) == "saved shortcut")
        #expect(defaults.string(forKey: OnboardingStorageKeys.stage) == "saved stage")
        switch evidence {
        case "default.store", "dictionary.store":
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(evidence).path))
        case "hasCompletedOnboarding":
            #expect(defaults.bool(forKey: evidence))
        case "activeConfigurationId":
            #expect(defaults.string(forKey: evidence) == activeMode)
        default:
            #expect(defaults.data(forKey: evidence) == savedModes)
        }
        #expect(defaults.bool(forKey: OnboardingSettings.preparedV2Key))
        #expect(!defaults.bool(forKey: OnboardingSettings.completedV2Key))
    }
}

import AppKit
import Foundation
import SwiftData
import UniformTypeIdentifiers

private final class BackupOptions: NSObject {
    let view: NSView

    private let allButton: NSButton
    private let individualButton: NSButton
    private let categoryButtons: [BackupCategory: NSButton]

    override init() {
        self.view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 188))
        self.allButton = NSButton(radioButtonWithTitle: String(localized: "All"), target: nil, action: nil)
        self.individualButton = NSButton(
            radioButtonWithTitle: String(localized: "Individual categories"), target: nil, action: nil)

        var buttons: [BackupCategory: NSButton] = [:]
        for category in BackupCategory.allCases {
            let button = NSButton(checkboxWithTitle: category.title, target: nil, action: nil)
            button.state = .on
            button.isEnabled = false
            buttons[category] = button
        }
        self.categoryButtons = buttons

        super.init()

        allButton.state = .on
        individualButton.state = .off
        allButton.target = self
        allButton.action = #selector(modeChanged(_:))
        individualButton.target = self
        individualButton.action = #selector(modeChanged(_:))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let categoryStack = NSStackView()
        categoryStack.orientation = .vertical
        categoryStack.alignment = .leading
        categoryStack.spacing = 6
        categoryStack.translatesAutoresizingMaskIntoConstraints = false

        for category in BackupCategory.allCases {
            guard let button = categoryButtons[category] else { continue }
            button.target = self
            button.action = #selector(categoryChanged(_:))
            categoryStack.addArrangedSubview(button)
        }

        view.addSubview(stack)
        view.addSubview(categoryStack)
        stack.addArrangedSubview(allButton)
        stack.addArrangedSubview(individualButton)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            categoryStack.topAnchor.constraint(equalTo: individualButton.bottomAnchor, constant: 6),
            categoryStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            categoryStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            categoryStack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])
    }

    var selectedCategories: Set<BackupCategory> {
        if allButton.state == .on {
            return Set(BackupCategory.allCases)
        }

        return Set(
            categoryButtons.compactMap { category, button in
                button.state == .on ? category : nil
            })
    }

    @objc private func modeChanged(_ sender: NSButton) {
        let useAll = sender == allButton
        allButton.state = useAll ? .on : .off
        individualButton.state = useAll ? .off : .on
        setCategoryButtonsEnabled(!useAll)
    }

    @objc private func categoryChanged(_ sender: NSButton) {
        guard individualButton.state != .on else { return }
        allButton.state = .off
        individualButton.state = .on
        setCategoryButtonsEnabled(true)
    }

    private func setCategoryButtonsEnabled(_ isEnabled: Bool) {
        for button in categoryButtons.values {
            button.isEnabled = isEnabled
        }
    }
}

class ImportExportService {
    static let shared = ImportExportService()
    private let currentSettingsVersion: String

    private let keyIsTextFormattingEnabled = "IsTextFormattingEnabled"

    private init() {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            self.currentSettingsVersion = version
        } else {
            self.currentSettingsVersion = "0.0.0"
        }
    }

    @MainActor
    func exportSettings(
        enhancementService: AIEnhancementService, recordingShortcutManager: RecordingShortcutManager,
        menuBarManager: MenuBarManager, mediaController: MediaController, playbackController: PlaybackController,
        recorderUIManager: RecorderUIManager, modelContext: ModelContext
    ) async {
        let modeManager = ModeManager.shared
        let emojiManager = EmojiManager.shared
        let launchAtLoginEnabled = await LaunchAtLoginManager.shared.currentEnabledStatus()

        let modeConfigs = modeManager.configurations
        let modeShortcuts = Dictionary(
            uniqueKeysWithValues: modeConfigs.compactMap { config -> (String, ShortcutBackup)? in
                guard let shortcut = ShortcutStore.shortcut(for: .mode(config.id)) else { return nil }
                return (config.id.uuidString, ShortcutBackup(shortcut))
            })

        // Export custom models
        let customModels = CustomCloudModelManager.shared.customModels.map { CustomModelBackup(model: $0) }

        // Fetch vocabulary words from SwiftData
        var exportedDictionaryItems: [WordBackup]? = nil
        let vocabularyDescriptor = FetchDescriptor<VocabularyWord>()
        if let items = try? modelContext.fetch(vocabularyDescriptor), !items.isEmpty {
            exportedDictionaryItems = items.map {
                WordBackup(word: $0.word, sectionID: $0.sectionID, soundsLike: $0.soundsLike)
            }
        }

        var vocabularySections: [DictionarySectionEntry]?
        if let sections = try? modelContext.fetch(FetchDescriptor<VocabularySection>()), !sections.isEmpty {
            vocabularySections = sections.map {
                DictionarySectionEntry(id: $0.id, name: $0.name, description: $0.sectionDescription)
            }
        }

        // Fetch word replacements from SwiftData
        var exportedWordReplacements: [String: String]? = nil
        let replacementsDescriptor = FetchDescriptor<WordReplacement>()
        if let replacements = try? modelContext.fetch(replacementsDescriptor), !replacements.isEmpty {
            exportedWordReplacements = Dictionary(
                replacements.map { ($0.originalText, $0.replacementText) }, uniquingKeysWith: { _, last in last })
        }

        let generalSettingsToExport = GeneralBackup(
            primaryRecordingShortcut: ShortcutStore.shortcut(for: .primaryRecording).map(ShortcutBackup.init),
            secondaryRecordingShortcut: ShortcutStore.shortcut(for: .secondaryRecording).map(ShortcutBackup.init),
            pasteLastTranscriptionShortcut: ShortcutStore.shortcut(for: .pasteLastTranscription).map(
                ShortcutBackup.init),
            pasteLastEnhancementShortcut: ShortcutStore.shortcut(for: .pasteLastEnhancement).map(ShortcutBackup.init),
            retryLastTranscriptionShortcut: ShortcutStore.shortcut(for: .retryLastTranscription).map(
                ShortcutBackup.init),
            cancelRecorderShortcut: ShortcutStore.shortcut(for: .cancelRecorder).map(ShortcutBackup.init),
            openHistoryWindowShortcut: ShortcutStore.shortcut(for: .openQuickHistory).map(ShortcutBackup.init),
            quickAddToDictionaryShortcut: ShortcutStore.shortcut(for: .quickAddToDictionary).map(ShortcutBackup.init),
            primaryRecordingShortcutRawValue: recordingShortcutManager.primaryRecordingShortcut.rawValue,
            secondaryRecordingShortcutRawValue: recordingShortcutManager.secondaryRecordingShortcut.rawValue,
            primaryRecordingShortcutModeRawValue: recordingShortcutManager.primaryRecordingShortcutMode.rawValue,
            secondaryRecordingShortcutModeRawValue: recordingShortcutManager.secondaryRecordingShortcutMode.rawValue,
            launchAtLoginEnabled: launchAtLoginEnabled,
            isMenuBarOnly: menuBarManager.isMenuBarOnly,
            showMenuBarIcon: menuBarManager.showMenuBarIcon,
            recorderType: recorderUIManager.recorderPanelStyle.rawValue,
            appAppearancePreference: AppAppearancePreference.stored.rawValue,
            appLanguagePreference: AppLanguagePreference.storedRawValue,
            isTranscriptionCleanupEnabled: UserDefaults.standard.bool(
                forKey: CleanupSettingsKeys.isTranscriptionCleanupEnabled),
            transcriptionRetentionMinutes: UserDefaults.standard.integer(
                forKey: CleanupSettingsKeys.transcriptionRetentionMinutes),
            isAudioCleanupEnabled: UserDefaults.standard.bool(forKey: CleanupSettingsKeys.isAudioCleanupEnabled),
            audioRetentionPeriod: UserDefaults.standard.integer(forKey: CleanupSettingsKeys.audioRetentionPeriod),

            isSystemMuteEnabled: mediaController.isSystemMuteEnabled,
            isPauseMediaEnabled: playbackController.isPauseMediaEnabled,
            audioResumptionDelay: mediaController.audioResumptionDelay,
            isSystemAudioLoweringEnabled: mediaController.isSystemAudioLoweringEnabled,
            systemAudioLoweringLevel: mediaController.systemAudioLoweringLevel,
            isTextFormattingEnabled: UserDefaults.standard.bool(forKey: keyIsTextFormattingEnabled),
            isExperimentalFeaturesEnabled: UserDefaults.standard.bool(forKey: "isExperimentalFeaturesEnabled"),
            restoreClipboardAfterPaste: UserDefaults.standard.bool(forKey: "restoreClipboardAfterPaste"),
            clipboardRestoreDelay: UserDefaults.standard.double(forKey: "clipboardRestoreDelay"),
            pasteMethod: PasteMethod.current().rawValue,
            smartPunctuationEnabled: UserDefaults.standard.bool(forKey: SmartPunctuation.settingsKey),
            finishAndSendKey: FinishAndSendSettings.selectedKey.rawValue,
            pinPasteTargetToRecordStart: PasteTargetSettings.isEnabled(),
            remoteClipboardPushCommand: UserDefaults.standard.string(forKey: PasteTargetSettings.remoteClipboardPushCommandKey),
            avoidsBluetoothDefaultMicrophone: AudioDeviceManager.shared.avoidsBluetoothDefaultMicrophone,
            isPauseBrowserMediaEnabled: playbackController.isPauseBrowserMediaEnabled,
            feedbackSounds: CustomSoundManager.shared.backup(),
            isAutoLearnDictionaryEnabled: AutoLearnSettings.isEnabled,
            autoLearnMinimumCorrections: AutoLearnSettings.minimumCorrections,
            autoLearnAIReviewMode: AutoLearnSettings.aiReviewMode.rawValue,
            isScreenVocabularyEnabled: ScreenVocabularySettings.isEnabled,
            keepMicrophoneReady: UserDefaults.standard.keepMicrophoneReady,
            labsFeatures: Labs.backup(),
            unloadsModelWhenIdle: IdleModelUnloadSettings.isEnabled(),
            modelIdleUnloadMinutes: IdleModelUnloadSettings.minutes(),
            rawRecordingShortcut: ShortcutStore.shortcut(for: .rawRecording).map(ShortcutBackup.init),
            isRawRecordingShortcutUnbound: ShortcutStore.shortcut(for: .rawRecording) == nil,
            meetings: .capture(),
            annotate: .capture()
        )

        let exportedSettings = BackupFile(
            version: currentSettingsVersion,
            promptFormat: AIEnhancementService.currentPromptFormat,
            customPrompts: enhancementService.customPrompts,
            modeConfigs: modeConfigs,
            modeShortcuts: modeShortcuts.isEmpty ? nil : modeShortcuts,
            vocabularyWords: exportedDictionaryItems,
            wordReplacements: exportedWordReplacements,
            generalSettings: generalSettingsToExport,
            customEmojis: emojiManager.customEmojis,
            customCloudModels: customModels,
            vocabularySections: vocabularySections
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted

        do {
            let jsonData = try encoder.encode(exportedSettings)

            let savePanel = NSSavePanel()
            savePanel.allowedContentTypes = [UTType.json]
            savePanel.nameFieldStringValue = "VoiceInk_Settings_Backup.json"
            savePanel.title = String(localized: "Export VoiceInk Settings")
            savePanel.message = String(localized: "Choose a location to save your settings.")

            DispatchQueue.main.async {
                if savePanel.runModal() == .OK {
                    if let url = savePanel.url {
                        do {
                            try jsonData.write(to: url)
                            self.showAlert(
                                title: String(localized: "Export Successful"),
                                message: String(
                                    format: String(localized: "Your settings have been successfully exported to %@."),
                                    url.lastPathComponent))
                        } catch {
                            self.showAlert(
                                title: String(localized: "Export Error"),
                                message: String(
                                    format: String(localized: "Could not save settings to file: %@"),
                                    error.localizedDescription))
                        }
                    }
                } else {
                    self.showAlert(
                        title: String(localized: "Export Canceled"),
                        message: String(localized: "The settings export operation was canceled."))
                }
            }
        } catch {
            self.showAlert(
                title: String(localized: "Export Error"),
                message: String(
                    format: String(localized: "Could not encode settings to JSON: %@"), error.localizedDescription))
        }
    }

    @MainActor
    func importSettings(
        enhancementService: AIEnhancementService, recordingShortcutManager: RecordingShortcutManager,
        menuBarManager: MenuBarManager, mediaController: MediaController, playbackController: PlaybackController,
        recorderUIManager: RecorderUIManager, modelContext: ModelContext,
        transcriptionModelManager: TranscriptionModelManager
    ) async {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [UTType.json]
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.title = String(localized: "Import VoiceInk Settings")
        openPanel.message = String(localized: "Choose a settings backup, then select what you want to import.")

        guard openPanel.runModal() == .OK else {
            showAlert(
                title: String(localized: "Import Canceled"),
                message: String(localized: "The settings import operation was canceled."))
            return
        }

        guard let url = openPanel.url else {
            showAlert(
                title: String(localized: "Import Error"),
                message: String(localized: "Could not get the file URL from the open panel."))
            return
        }

        do {
            let jsonData = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            let backup = try decoder.decode(BackupFile.self, from: jsonData)

            if backup.version != currentSettingsVersion {
                showAlert(
                    title: String(localized: "Version Mismatch"),
                    message: String(
                        format: String(
                            localized:
                                "The imported settings file (version %@) is from a different version than your application (version %@). Proceeding with import, but be aware of potential incompatibilities."
                        ), backup.version, currentSettingsVersion))
            }

            guard let selectedCategories = presentImportSelectionDialog() else {
                showAlert(
                    title: String(localized: "Import Canceled"),
                    message: String(localized: "No settings were imported."))
                return
            }

            guard !selectedCategories.isEmpty else {
                showAlert(
                    title: String(localized: "Import Error"),
                    message: String(localized: "Select at least one category to import."))
                return
            }

            let imported = try await BackupImporter.apply(
                backup,
                categories: selectedCategories,
                enhancementService: enhancementService,
                recordingShortcutManager: recordingShortcutManager,
                menuBarManager: menuBarManager,
                mediaController: mediaController,
                playbackController: playbackController,
                recorderUIManager: recorderUIManager,
                modelContext: modelContext,
                transcriptionModelManager: transcriptionModelManager
            )
            guard imported else { return }

            showImportSuccessAlert(
                message: String(
                    format: String(localized: "Settings imported successfully from %@.\n\nImported: %@."),
                    url.lastPathComponent, categorySummary(for: selectedCategories)),
                needsAPIKeyReminder: needsAPIKeyReminder(for: selectedCategories)
            )
        } catch {
            showAlert(
                title: String(localized: "Import Error"),
                message: String(
                    format: String(
                        localized:
                            "Error importing settings: %@. The file might be corrupted or not in the correct format."),
                    error.localizedDescription))
        }
    }

    private func presentImportSelectionDialog() -> Set<BackupCategory>? {
        let accessory = BackupOptions()
        let alert = NSAlert()
        alert.messageText = String(localized: "Import Settings")
        alert.informativeText = String(localized: "Choose what to import from this backup.")
        alert.alertStyle = .informational
        alert.accessoryView = accessory.view
        alert.addButton(withTitle: String(localized: "Import"))
        alert.addButton(withTitle: String(localized: "Cancel"))

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            return nil
        }

        return accessory.selectedCategories
    }

    private func categorySummary(for categories: Set<BackupCategory>) -> String {
        if categories == Set(BackupCategory.allCases) {
            return String(localized: "All settings")
        }

        return BackupCategory.allCases
            .filter { categories.contains($0) }
            .map(\.title)
            .joined(separator: ", ")
    }

    private func needsAPIKeyReminder(for categories: Set<BackupCategory>) -> Bool {
        !categories.isDisjoint(with: [.prompts, .modes, .customModels])
    }

    private func showAlert(title: String, message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.addButton(withTitle: String(localized: "OK"))
            alert.runModal()
        }
    }

    private func showImportSuccessAlert(message: String, needsAPIKeyReminder: Bool) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = String(localized: "Import Successful")
            var informativeText = message
            if needsAPIKeyReminder {
                informativeText +=
                    "\n\n"
                    + String(
                        localized:
                            "IMPORTANT: If you were using AI enhancement features, please make sure to reconfigure your API keys in the AI Models section."
                    )
            }
            informativeText +=
                "\n\n" + String(localized: "It is recommended to restart VoiceInk for all changes to take full effect.")
            alert.informativeText = informativeText
            alert.alertStyle = .informational
            alert.addButton(withTitle: String(localized: "OK"))
            if needsAPIKeyReminder {
                alert.addButton(withTitle: String(localized: "Configure API Keys"))
            }

            let response = alert.runModal()
            if needsAPIKeyReminder && response == .alertSecondButtonReturn {
                NotificationCenter.default.post(
                    name: .navigateToDestination,
                    object: nil,
                    userInfo: ["destination": "AI Models"]
                )
            }
        }
    }
}

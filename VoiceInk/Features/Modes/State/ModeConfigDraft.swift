import Foundation

struct ModeConfigDraft {
    var id: UUID
    var name: String
    var icon: ModeIcon
    var appConfigs: [AppConfig]
    var websiteConfigs: [URLConfig]
    var triggerGroups: [ModeTriggerGroup]
    var triggerWords: [String]
    var isAIEnhancementEnabled: Bool
    var selectedPromptId: UUID?
    var selectedTranscriptionModelName: String?
    var isRealtimeTranscriptionEnabled: Bool
    var selectedLanguage: String?
    var selectedLanguages: [String]?

    var transcriptionLanguages: [String] {
        TranscriptionLanguageSupport.normalizedSelection(
            selectedLanguages ?? selectedLanguage.map { [$0] } ?? UserDefaults.standard.selectedTranscriptionLanguages
        )
    }

    mutating func setTranscriptionLanguages(_ languages: [String]) {
        let selection = TranscriptionLanguageSupport.normalizedSelection(languages)
        selectedLanguages = selection
        selectedLanguage = TranscriptionLanguageSupport.recognitionLanguage(for: selection)
    }
    var isTextFormattingEnabled: Bool
    var useClipboardContext: Bool
    var editing = DictationEditing()
    var useSelectedTextContext: Bool
    var useScreenCapture: Bool
    var selectedAIProvider: String?
    var selectedAIModel: String?
    var outputMode: ModeOutputMode
    var autoSendKey: FinishAndSendKey
    var customCommand: String
    var isDefault: Bool
    var isTranscriptionFormattingExpanded: Bool

    private var sourceConfig: ModeConfig?

    init(mode: ConfigurationMode, modeManager: ModeManager) {
        switch mode {
        case .add:
            let inheritedConfig = modeManager.currentEffectiveConfiguration

            id = UUID()
            name = ""
            icon = .defaultIcon
            appConfigs = []
            websiteConfigs = []
            triggerGroups = []
            triggerWords = []
            isAIEnhancementEnabled = false
            selectedPromptId = inheritedConfig?.selectedPrompt.flatMap { UUID(uuidString: $0) }
            selectedTranscriptionModelName = inheritedConfig?.selectedTranscriptionModelName
            isRealtimeTranscriptionEnabled = true
            selectedLanguage = inheritedConfig?.selectedLanguage
            selectedLanguages = inheritedConfig?.selectedLanguages
            isTextFormattingEnabled = true
            useClipboardContext = false
            useSelectedTextContext = false
            useScreenCapture = true
            let inheritProvider = inheritedConfig?.selectedAIProvider != AIProvider.codex.rawValue
            selectedAIProvider = inheritProvider ? inheritedConfig?.selectedAIProvider : nil
            selectedAIModel = inheritProvider ? inheritedConfig?.selectedAIModel : nil
            outputMode = .paste
            autoSendKey = .none
            customCommand = inheritedConfig?.customCommand?.command ?? ""
            isDefault = false
            isTranscriptionFormattingExpanded = false
            sourceConfig = nil

        case .edit(let config):
            let latestConfig = modeManager.getConfiguration(with: config.id) ?? config
            id = latestConfig.id
            name = latestConfig.name
            icon = latestConfig.icon
            appConfigs = latestConfig.appConfigs ?? []
            websiteConfigs = latestConfig.urlConfigs ?? []
            triggerGroups = latestConfig.triggerGroups ?? []
            triggerWords = latestConfig.triggerWords
            isAIEnhancementEnabled = latestConfig.isAIEnhancementEnabled
            selectedPromptId = latestConfig.selectedPrompt.flatMap { UUID(uuidString: $0) }
            selectedTranscriptionModelName = latestConfig.selectedTranscriptionModelName
            isRealtimeTranscriptionEnabled = latestConfig.isRealtimeTranscriptionEnabled
            selectedLanguage = latestConfig.selectedLanguage
            selectedLanguages = latestConfig.selectedLanguages
            isTextFormattingEnabled = latestConfig.isTextFormattingEnabled
            useClipboardContext = latestConfig.useClipboardContext
            editing = latestConfig.editing
            useSelectedTextContext = latestConfig.useSelectedTextContext
            useScreenCapture = latestConfig.useScreenCapture
            selectedAIProvider = latestConfig.selectedAIProvider
            selectedAIModel = latestConfig.selectedAIModel
            outputMode = latestConfig.outputMode
            autoSendKey = latestConfig.autoSendKey
            customCommand = latestConfig.customCommand?.command ?? ""
            isDefault = latestConfig.isDefault
            isTranscriptionFormattingExpanded = false
            sourceConfig = latestConfig
        }
    }

    var canSave: Bool {
        !name.isEmpty
    }

    mutating func applyAddModeDefaults(snapshot: ModeFormWarmupSnapshot) {
        let connectedProviders = snapshot.connectedAIProviders
        let inheritedProvider = selectedAIProvider.flatMap(AIProvider.init(rawValue:))
        let provider =
            inheritedProvider.flatMap { provider in
                provider != .codex && connectedProviders.contains(provider) ? provider : nil
            } ?? connectedProviders.first { $0 != .codex }

        selectedAIProvider = provider?.rawValue
        guard let provider, provider != .localCLI else {
            selectedAIModel = nil
            return
        }

        if provider == .voiceInkRefine {
            selectedAIModel = provider.defaultModel
            return
        }

        let availableModels = snapshot.availableModels(for: provider)
        if let selectedAIModel,
            !selectedAIModel.isEmpty,
            (provider.supportsCustomModelID || availableModels.isEmpty || availableModels.contains(selectedAIModel))
        {
            return
        }

        selectedAIModel = snapshot.selectedModel(for: provider)
    }

    mutating func selectInitialCodexModel(available: [String], preferred: String) {
        guard selectedAIProvider == AIProvider.codex.rawValue, selectedAIModel?.isEmpty != false,
              let first = available.first else { return }
        selectedAIModel = available.contains(preferred) ? preferred : first
    }

    mutating func inheritUsableTranscriptionModelSelection(from snapshot: ModeFormWarmupSnapshot) {
        if let selectedTranscriptionModelName,
            snapshot.hasUsableTranscriptionModel(named: selectedTranscriptionModelName)
        {
            return
        }

        selectedTranscriptionModelName = snapshot.usableTranscriptionModels.first?.selectionKey
    }

    mutating func ensurePromptSelection(firstPromptId: UUID?) {
        guard selectedAIProvider != AIProvider.voiceInkRefine.rawValue else {
            return
        }

        if isAIEnhancementEnabled && selectedPromptId == nil {
            selectedPromptId = firstPromptId
        }
    }

    /// Applies a model that keeps the mode's languages; otherwise returns the change to confirm first.
    mutating func selectTranscriptionModel(_ model: any TranscriptionModel) -> TranscriptionLanguageChange? {
        guard selectedTranscriptionModelName != model.selectionKey else { return nil }
        if let languageChange = TranscriptionLanguageChange(selection: transcriptionLanguages, model: model) {
            return languageChange
        }
        selectedTranscriptionModelName = model.selectionKey
        return nil
    }

    mutating func useCompatibleLanguage(for model: any TranscriptionModel) {
        setTranscriptionLanguages(TranscriptionLanguageSupport.validLanguagesOrFallback(transcriptionLanguages, for: model))
    }

    mutating func applyOutputRules(canRespond: Bool) {
        if outputMode == .respond && !canRespond {
            outputMode = .paste
        }

        if outputMode != .paste {
            autoSendKey = .none
        }

        if outputMode == .respond {
            isDefault = false
        }
    }

    func makeConfig(mode: ConfigurationMode) -> ModeConfig {
        let savedAutoSendKey: FinishAndSendKey = outputMode == .paste ? autoSendKey : .none
        let savedIsDefault = outputMode == .respond ? false : isDefault
        let savedCustomCommand = makeCustomCommand()

        switch mode {
        case .add:
            return ModeConfig(
                id: id,
                name: name,
                icon: icon,
                appConfigs: appConfigs.isEmpty ? nil : appConfigs,
                urlConfigs: websiteConfigs.isEmpty ? nil : websiteConfigs,
                triggerGroups: triggerGroups.isEmpty ? nil : triggerGroups,
                triggerWords: triggerWords,
                isAIEnhancementEnabled: isAIEnhancementEnabled,
                selectedPrompt: selectedPromptId?.uuidString,
                selectedTranscriptionModelName: selectedTranscriptionModelName,
                isRealtimeTranscriptionEnabled: isRealtimeTranscriptionEnabled,
                selectedLanguage: selectedLanguage,
                selectedLanguages: selectedLanguages,
                editing: editing,
                useClipboardContext: useClipboardContext,
                useSelectedTextContext: useSelectedTextContext,
                useScreenCapture: useScreenCapture,
                isTextFormattingEnabled: isTextFormattingEnabled,
                selectedAIProvider: selectedAIProvider,
                selectedAIModel: selectedAIModel,
                outputMode: outputMode,
                autoSendKey: savedAutoSendKey,
                customCommand: savedCustomCommand,
                isDefault: savedIsDefault
            )

        case .edit(let config):
            var updatedConfig = sourceConfig ?? config
            updatedConfig.name = name
            updatedConfig.icon = icon
            updatedConfig.appConfigs = appConfigs.isEmpty ? nil : appConfigs
            updatedConfig.urlConfigs = websiteConfigs.isEmpty ? nil : websiteConfigs
            updatedConfig.triggerGroups = triggerGroups.isEmpty ? nil : triggerGroups
            updatedConfig.triggerWords = ModeConfig.normalizedTriggerWords(triggerWords)
            updatedConfig.isAIEnhancementEnabled = isAIEnhancementEnabled
            updatedConfig.selectedPrompt = selectedPromptId?.uuidString
            updatedConfig.selectedTranscriptionModelName = selectedTranscriptionModelName
            updatedConfig.isRealtimeTranscriptionEnabled = isRealtimeTranscriptionEnabled
            updatedConfig.selectedLanguage = selectedLanguage
            updatedConfig.selectedLanguages = selectedLanguages
            updatedConfig.isTextFormattingEnabled = isTextFormattingEnabled
            updatedConfig.useClipboardContext = useClipboardContext
            updatedConfig.editing = editing
            updatedConfig.useSelectedTextContext = useSelectedTextContext
            updatedConfig.useScreenCapture = useScreenCapture
            updatedConfig.selectedAIProvider = selectedAIProvider
            updatedConfig.selectedAIModel = selectedAIModel
            updatedConfig.outputMode = outputMode
            updatedConfig.autoSendKey = savedAutoSendKey
            updatedConfig.customCommand = savedCustomCommand
            updatedConfig.isDefault = savedIsDefault
            return updatedConfig
        }
    }

    private func makeCustomCommand() -> ModeCustomCommand? {
        let command = ModeCustomCommand(command: customCommand)
        return command.trimmedCommand == nil ? nil : command
    }
}

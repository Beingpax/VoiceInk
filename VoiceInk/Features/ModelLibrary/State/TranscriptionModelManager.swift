import Foundation
import SwiftUI
import os

@MainActor
class TranscriptionModelManager: ObservableObject {
    @Published var currentTranscriptionModel: (any TranscriptionModel)?
    @Published var allAvailableModels: [any TranscriptionModel] = TranscriptionModelRegistry.models
    @Published private(set) var installedLocalModelNames: Set<String> = ["apple-speech"]
    @Published private(set) var hasLoadedInstallationSnapshot = false
    @Published private(set) var configuredCloudProviderKeys: Set<String>?
    @Published private(set) var configuredCustomModelIDs: Set<UUID>?

    private var installationRefreshTask: Task<Void, Never>?
    private var providerConfigurationRefreshTask: Task<Void, Never>?

    private weak var whisperModelManager: WhisperModelManager?
    private weak var fluidAudioModelManager: FluidAudioModelManager?
    private let transcribeCppModelManager = TranscribeCppModelManager.shared

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscriptionModelManager")

    init(whisperModelManager: WhisperModelManager, fluidAudioModelManager: FluidAudioModelManager) {
        self.whisperModelManager = whisperModelManager
        self.fluidAudioModelManager = fluidAudioModelManager

        // Wire up deletion callbacks so each manager notifies this manager.
        whisperModelManager.onModelDeleted = { [weak self] modelName in
            self?.handleModelDeleted(modelName)
        }
        fluidAudioModelManager.onModelDeleted = { [weak self] modelName in
            self?.handleModelDeleted(modelName)
        }
        transcribeCppModelManager.onModelDeleted = { [weak self] modelName in
            self?.handleModelDeleted(modelName)
        }

        // Wire up "models changed" callbacks so this manager rebuilds allAvailableModels.
        whisperModelManager.onModelsChanged = { [weak self] in
            self?.refreshAllAvailableModels()
        }
        fluidAudioModelManager.onModelsChanged = { [weak self] in
            self?.refreshAllAvailableModels()
        }
        transcribeCppModelManager.onModelsChanged = { [weak self] in
            self?.refreshAllAvailableModels()
        }
        refreshLocalModelInstallation()
    }

    // MARK: - Computed: usable models

    var installedTranscriptionModels: [any TranscriptionModel] {
        allAvailableModels.filter {
            $0.provider.transcribesLocally && installedLocalModelNames.contains($0.name) && isAvailableOnCurrentOS($0)
        }
    }

    var usableModels: [any TranscriptionModel] {
        allAvailableModels.filter { model in
            switch model.provider {
            case .whisper:
                return whisperModelManager?.availableModels.contains { $0.name == model.name } ?? false
            case .fluidAudio:
                return fluidAudioModelManager?.isFluidAudioModelDownloaded(named: model.name) ?? false
            case .transcribeCpp:
                return transcribeCppModelManager.isModelDownloaded(named: model.name)
            case .nativeApple:
                if #available(macOS 26, *) { return true } else { return false }
            case .custom:
                return true
            default:
                if let cloudProvider = CloudProviderRegistry.provider(for: model.provider) {
                    return APIKeyManager.shared.hasAPIKey(forProvider: cloudProvider.providerKey)
                }
                return false
            }
        }
    }

    func isAvailableOnCurrentOS(_ model: any TranscriptionModel) -> Bool {
        switch model.provider {
        case .nativeApple:
            if #available(macOS 26, *) { return true } else { return false }
        default:
            return true
        }
    }

    // MARK: - Model loading from UserDefaults

    func loadCurrentTranscriptionModel() {
        if let savedModelName = UserDefaults.standard.string(forKey: "CurrentTranscriptionModel"),
            let savedModel = TranscriptionModelRegistry.model(forSelectionKey: savedModelName, in: allAvailableModels)
        {
            guard isAvailableOnCurrentOS(savedModel) else {
                UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
                currentTranscriptionModel = nil
                return
            }

            currentTranscriptionModel = savedModel
            ensureSelectedLanguageIsSupported(by: savedModel)
        }
    }

    // MARK: - Set default model

    func setDefaultTranscriptionModel(_ model: any TranscriptionModel) {
        guard isAvailableOnCurrentOS(model) else {
            NotificationManager.shared.showNotification(
                title: String(format: String(localized: "%@ requires macOS 26 or later"), model.displayName),
                type: .error
            )
            return
        }

        self.currentTranscriptionModel = model
        UserDefaults.standard.set(model.selectionKey, forKey: "CurrentTranscriptionModel")
        ensureSelectedLanguageIsSupported(by: model)

        if model.provider != .whisper {
            whisperModelManager?.loadedWhisperModel = nil
            whisperModelManager?.isModelLoaded = true
        }

        NotificationCenter.default.post(name: .didChangeModel, object: nil, userInfo: ["modelName": model.name])
        NotificationCenter.default.post(name: .AppSettingsDidChange, object: nil)
    }

    private func ensureSelectedLanguageIsSupported(by model: any TranscriptionModel) {
        let currentLanguages = UserDefaults.standard.selectedTranscriptionLanguages
        let compatibleLanguages = TranscriptionLanguageSupport.validLanguagesOrFallback(currentLanguages, for: model)

        if currentLanguages != compatibleLanguages {
            UserDefaults.standard.selectedTranscriptionLanguages = compatibleLanguages
            NotificationCenter.default.post(name: .languageDidChange, object: nil)
        }
    }

    // MARK: - Refresh all available models

    func refreshAllAvailableModels() {
        let currentSelection = currentTranscriptionModel?.selectionKey
            ?? UserDefaults.standard.string(forKey: "CurrentTranscriptionModel")
        var models = TranscriptionModelRegistry.models

        for whisperModel in whisperModelManager?.availableModels ?? [] {
            if !models.contains(where: { $0.name == whisperModel.name }) {
                let importedModel = ImportedWhisperModel(fileBaseName: whisperModel.name)
                models.append(importedModel)
            }
        }

        allAvailableModels = models
        refreshLocalModelInstallation()
        refreshCloudProviderConfiguration()

        if let currentSelection,
            let updatedModel = TranscriptionModelRegistry.model(forSelectionKey: currentSelection, in: allAvailableModels)
        {
            if isAvailableOnCurrentOS(updatedModel) {
                setDefaultTranscriptionModel(updatedModel)
            } else {
                currentTranscriptionModel = nil
                UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
            }
        } else {
            currentTranscriptionModel = nil
        }
    }

    func refreshLocalModelInstallation() {
        installationRefreshTask?.cancel()
        let whisperNames = Set(whisperModelManager?.availableModels.map(\.name) ?? [])
        let fluidAudioNames = allAvailableModels.filter { $0.provider == .fluidAudio }.map(\.name)
        let transcribeCppNames = allAvailableModels.filter { $0.provider == .transcribeCpp }.map(\.name)

        installationRefreshTask = Task { [weak self] in
            let scan = Task.detached(priority: .utility) {
                var installedNames = whisperNames.union(["apple-speech"])
                for name in fluidAudioNames {
                    guard !Task.isCancelled else { return installedNames }
                    if FluidAudioModelManager.isModelDownloaded(named: name) {
                        installedNames.insert(name)
                    }
                }
                for name in transcribeCppNames {
                    guard !Task.isCancelled else { return installedNames }
                    if TranscribeCppModelCatalog.artifact(for: name)?.installedModelFileURL != nil {
                        installedNames.insert(name)
                    }
                }
                return installedNames
            }
            let installedNames = await withTaskCancellationHandler {
                await scan.value
            } onCancel: {
                scan.cancel()
            }
            guard !Task.isCancelled else { return }
            self?.installedLocalModelNames = installedNames
            self?.hasLoadedInstallationSnapshot = true
        }
    }

    func refreshCloudProviderConfiguration() {
        providerConfigurationRefreshTask?.cancel()
        let providerKeys = Set(CloudProviderRegistry.allProviders.map { $0.providerKey.lowercased() })
            .union(AIProvider.allCases.filter { $0.requiresAPIKey && $0 != .custom }.map { $0.rawValue.lowercased() })
        let customIDs = allAvailableModels.compactMap { ($0 as? CustomCloudModel)?.id }

        providerConfigurationRefreshTask = Task { [weak self] in
            let scan = Task.detached(priority: .utility) {
                var configuredKeys = Set<String>()
                for providerKey in providerKeys {
                    guard !Task.isCancelled else { return (configuredKeys, Set<UUID>()) }
                    if APIKeyManager.shared.hasAPIKey(forProvider: providerKey) {
                        configuredKeys.insert(providerKey)
                    }
                }
                let configuredCustomIDs = Set(customIDs.filter { id in
                    !Task.isCancelled && APIKeyManager.shared.hasCustomModelAPIKey(forModelId: id)
                })
                return (configuredKeys, configuredCustomIDs)
            }
            let (configuredKeys, configuredCustomIDs) = await withTaskCancellationHandler {
                await scan.value
            } onCancel: {
                scan.cancel()
            }
            guard !Task.isCancelled, let self else { return }
            if self.configuredCloudProviderKeys != configuredKeys {
                self.configuredCloudProviderKeys = configuredKeys
            }
            self.configuredCustomModelIDs = configuredCustomIDs
        }
    }

    func refreshOpenRouterCatalog() async {
        do {
            try await OpenRouterTranscriptionCatalog.refresh()
            refreshAllAvailableModels()
        } catch {
            logger.error("Failed to refresh OpenRouter transcription models: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Clear current model

    func clearCurrentTranscriptionModel() {
        currentTranscriptionModel = nil
        UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
    }

    // MARK: - Handle model deletion callback

    /// Called when one of the local model managers deletes a model.
    func handleModelDeleted(_ modelName: String) {
        if currentTranscriptionModel?.name == modelName {
            currentTranscriptionModel = nil
            UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
            whisperModelManager?.loadedWhisperModel = nil
            whisperModelManager?.isModelLoaded = false
            UserDefaults.standard.removeObject(forKey: "CurrentModel")
        }
        refreshAllAvailableModels()
    }
}

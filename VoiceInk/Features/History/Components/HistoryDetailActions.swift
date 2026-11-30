import AppKit
import SwiftData
import SwiftUI

/// Retranscribe and re-enhance for the History detail, used by History, the Dashboard and
/// Quick History.
@MainActor
final class HistoryDetailActions: ObservableObject {
    enum Work {
        case retranscribing
        case enhancing
    }

    @Published private(set) var work: Work?
    @Published private(set) var promptOverride: CustomPrompt?

    var isWorking: Bool { work != nil }

    static var selectedMode: ModeConfig? {
        ModeManager.shared.currentEffectiveConfiguration
    }

    static func enhancementConfiguration(
        enhancementService: AIEnhancementService
    ) -> EnhancementRuntimeConfiguration? {
        guard let aiService = enhancementService.getAIService() else { return nil }
        return ModeRuntimeResolver.currentEnhancementConfiguration(
            mode: selectedMode,
            enhancementService: enhancementService,
            aiService: aiService
        )
    }

    func promptTitle(for transcription: Transcription, enhancementService: AIEnhancementService) -> String {
        promptOverride?.title
            ?? transcription.promptName
            ?? Self.enhancementConfiguration(enhancementService: enhancementService)?.prompt?.title
            ?? String(localized: "Select Prompt")
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: url.deletingLastPathComponent().path)
    }

    // MARK: - Retranscribe

    func retranscribe(
        _ transcription: Transcription,
        using mode: ModeConfig,
        engine: VoiceInkEngine,
        modelContext: ModelContext,
        onUpdated: @escaping (Transcription) -> Void
    ) {
        guard let audioURL = transcription.availableHistoryAudioURL else {
            showError(String(localized: "Audio file is unavailable"))
            return
        }
        guard let configuration = ModeRuntimeResolver.transcriptionConfiguration(
            mode: mode,
            transcriptionModelManager: engine.transcriptionModelManager
        ) else {
            showError(String(localized: "No transcription model selected"))
            return
        }

        work = .retranscribing
        let service = AudioTranscriptionService(modelContext: modelContext, engine: engine)

        Task {
            do {
                let result = try await service.retranscribeAudio(
                    from: audioURL,
                    using: configuration.model,
                    mode: mode
                )
                work = nil
                if let failure = result.enhancementFailure {
                    NotificationManager.shared.showNotification(
                        title: EnhancementFailureFormatter.transcriptionSavedMessage(description: failure),
                        type: .warning
                    )
                } else {
                    NotificationManager.shared.showNotification(
                        title: String(localized: "Retranscription successful"),
                        type: .success,
                        duration: 1.0
                    )
                }
                onUpdated(result.transcription)
            } catch {
                work = nil
                showError(
                    error.localizedDescription.isEmpty
                        ? String(localized: "Retranscription failed")
                        : error.localizedDescription
                )
            }
        }
    }

    // MARK: - Enhance

    func enhance(
        _ transcription: Transcription,
        using prompt: CustomPrompt,
        enhancementService: AIEnhancementService,
        modelContext: ModelContext
    ) {
        guard let baseConfiguration = Self.enhancementConfiguration(enhancementService: enhancementService) else {
            promptOverride = nil
            showError(String(localized: "AI Enhancement is not enabled or configured"))
            return
        }

        promptOverride = prompt
        work = .enhancing
        let configuration = baseConfiguration.replacingPrompt(prompt)

        Task {
            do {
                transcription.aiEnhancementModelName =
                    configuration.modelName ?? configuration.provider?.defaultModel
                transcription.promptName = configuration.prompt?.title
                let result = try await enhancementService.enhance(
                    transcription.text,
                    configuration: configuration
                )
                transcription.enhancedText = result.text
                transcription.aiEnhancementModelName =
                    configuration.modelName ?? configuration.provider?.defaultModel
                transcription.promptName = result.promptName ?? configuration.prompt?.title
                transcription.enhancementDuration = result.duration
                transcription.aiRequestSystemMessage = result.systemMessage
                transcription.aiRequestUserMessage = result.userMessage
                do {
                    try modelContext.save()
                } catch {
                    modelContext.rollback()
                    promptOverride = nil
                    work = nil
                    showError(
                        error.localizedDescription.isEmpty
                            ? String(localized: "Could not save re-enhancement")
                            : error.localizedDescription
                    )
                    return
                }
                promptOverride = nil
                work = nil
                NotificationManager.shared.showNotification(
                    title: String(localized: "Re-enhancement successful"),
                    type: .success,
                    duration: 1.0
                )
            } catch {
                promptOverride = nil
                work = nil
                let description = EnhancementFailureFormatter.description(for: error)
                showError(EnhancementFailureFormatter.reEnhancementMessage(description: description))
            }
        }
    }

    private func showError(_ title: String) {
        NotificationManager.shared.showNotification(title: title, type: .error, duration: 3.0)
    }
}

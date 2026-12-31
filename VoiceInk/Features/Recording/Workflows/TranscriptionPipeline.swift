import Foundation
import SwiftData
import os

/// Handles the full post-recording pipeline:
/// transcribe → filter → vocabulary-correct → format → word-replace → AI enhance → deliver → save
@MainActor
class TranscriptionPipeline {
    struct AssistantHooks {
        let isFollowUp: Bool
        let sendFollowUp: (String, Transcription) async -> Void
        let startResponse: (String, EnhancementRuntimeConfiguration) async -> Void
        let showResponse: (String, String?) async -> Void
        let failResponse: (String) async -> Void

        static let inactive = AssistantHooks(
            isFollowUp: false,
            sendFollowUp: { _, _ in },
            startResponse: { _, _ in },
            showResponse: { _, _ in },
            failResponse: { _ in }
        )
    }

    private let modelContext: ModelContext
    private let serviceRegistry: TranscriptionServiceRegistry
    private let enhancementService: AIEnhancementService?
    private let delivery = TranscriptionDelivery()
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscriptionPipeline")

    init(
        modelContext: ModelContext,
        serviceRegistry: TranscriptionServiceRegistry,
        enhancementService: AIEnhancementService?
    ) {
        self.modelContext = modelContext
        self.serviceRegistry = serviceRegistry
        self.enhancementService = enhancementService
    }

    /// Run the full pipeline for a given transcription record.
    /// - Parameters:
    ///   - transcription: The pending Transcription SwiftData object to populate and save.
    ///   - audioURL: The recorded audio file.
    ///   - transcriptionConfiguration: Mode-resolved transcription engine settings for this phase.
    ///   - session: An active streaming session if one was prepared, otherwise nil.
    ///   - vocabularyPreparation: Saved vocabulary plus any screen names ready by transcription completion.
    ///   - onStateChange: Called when the pipeline moves to a new recording state (e.g. `.enhancing`).
    ///   - shouldCancel: Returns true if the user requested cancellation.
    ///   - onCancel: Called when cancellation is detected to cancel active session state.
    ///   - onDismiss: Called when delivery should close the recorder panel.
    func run(
        transcription: Transcription,
        audioURL: URL,
        transcriptionConfiguration: TranscriptionRuntimeConfiguration,
        formattingConfiguration resolveFormattingConfiguration: @escaping () -> TranscriptionFormattingConfiguration,
        session: TranscriptionSession?,
        triggerWordModeSelection: @escaping (String) -> String? = { _ in nil },
        enhancementConfiguration: @escaping () -> EnhancementRuntimeConfiguration?,
        vocabularyPreparation: RecordingVocabularyPreparation,
        recordingContextSnapshot: () -> RecordingContextSnapshot? = { nil },
        cancelContextCapture: () -> Void = {},
        outputConfiguration: @escaping () -> OutputRuntimeConfiguration,
        sendAfterPaste: Bool = false,
        onStateChange: @escaping (RecordingState) -> Void,
        shouldCancel: () -> Bool,
        onCancel: @escaping () async -> Void,
        onDismiss: @escaping () async -> Void,
        assistant: AssistantHooks = .inactive
    ) async {
        defer {
            cancelContextCapture()
            vocabularyPreparation.finish()
        }
        let model = transcriptionConfiguration.model
        var finalText: String?
        var responseError: String?
        var outputForDelivery: OutputRuntimeConfiguration?
        var responseConfig: EnhancementRuntimeConfiguration?

        func finishCanceledTranscription() async {
            vocabularyPreparation.finish()
            await onCancel()

            let canceledDuration: TimeInterval?
            if transcription.duration > 0 {
                canceledDuration = nil
            } else {
                let duration = await AudioFileMetadata.duration(for: audioURL)
                canceledDuration = duration > 0 ? duration : nil
            }

            transcription.markAsCanceledTranscription(
                duration: canceledDuration,
                modelName: transcription.transcriptionModelName ?? model.displayName
            )
            SessionMetricRecorder.recordOutcome(of: transcription, in: modelContext)

            do {
                try modelContext.save()
                DashboardStatsCache.statsDidChange()
            } catch {
                logger.error("Failed to save canceled transcription: \(error, privacy: .public)")
            }
        }

        if shouldCancel() {
            await finishCanceledTranscription()
            return
        }

        do {
            let transcriptionVocabulary = vocabularyPreparation.current
            let transcriptionStart = Date()
            var text: String
            if let session {
                text = try await session.transcribe(audioURL: audioURL, vocabulary: transcriptionVocabulary)
            } else {
                text = try await serviceRegistry.transcribe(
                    audioURL: audioURL,
                    model: model,
                    context: transcriptionConfiguration.requestContext.withVocabulary(transcriptionVocabulary)
                )
            }
            let vocabulary = vocabularyPreparation.finish()
            let modelOutput = text
            text = TranscriptionOutputFilter.filter(text, language: transcriptionConfiguration.language)
            let transcriptionDuration = Date().timeIntervalSince(transcriptionStart)

            if shouldCancel() {
                await finishCanceledTranscription()
                return
            }

            text = text.trimmingCharacters(in: .whitespacesAndNewlines)

            if !assistant.isFollowUp,
                let processedText = triggerWordModeSelection(text)
            {
                text = processedText
            }

            text = try await vocabulary.correctTranscription(text)
            if shouldCancel() {
                await finishCanceledTranscription()
                return
            }

            let formattingConfiguration = resolveFormattingConfiguration()
            let resolvedEnhancementConfiguration = enhancementConfiguration()
            let resolvedOutputConfiguration = outputConfiguration()
            let modeMetadata = metadata(
                for: formattingConfiguration.mode ?? resolvedEnhancementConfiguration?.mode
                    ?? resolvedOutputConfiguration.mode ?? transcriptionConfiguration.mode
            )

            if formattingConfiguration.isTextFormattingEnabled {
                text = ParagraphFormatter.format(text, keepingLineBreaks: model.provider == .speechify)
            }

            text = WordReplacementService.shared.applyReplacements(to: text, using: modelContext)
            let cleanedText = text

            let actualDuration = await AudioFileMetadata.duration(for: audioURL)

            transcription.text = cleanedText
            transcription.rawText = Transcription.storedRawText(modelOutput, processedText: cleanedText)
            transcription.duration = actualDuration
            transcription.transcriptionModelName = model.displayName
            transcription.transcriptionDuration = transcriptionDuration
            transcription.modeName = modeMetadata.name
            transcription.modeEmoji = modeMetadata.emoji
            finalText = cleanedText

            if !assistant.isFollowUp {
                let shouldRespondInRecorder =
                    resolvedOutputConfiguration.outputMode == .respond
                    && resolvedEnhancementConfiguration?.isEnabled == true
                    && resolvedEnhancementConfiguration.map { configuration in
                        enhancementService?.isConfigured(for: configuration) == true
                    } == true
                outputForDelivery = resolvedOutputConfiguration
                responseConfig = shouldRespondInRecorder ? resolvedEnhancementConfiguration : nil

                let isSkipShortEnhancementEnabled = UserDefaults.standard.bool(forKey: "SkipShortEnhancement")
                let savedThreshold = UserDefaults.standard.integer(forKey: "ShortEnhancementWordThreshold")
                let shortEnhancementWordThreshold = savedThreshold > 0 ? savedThreshold : 3
                let isShortTranscription =
                    !shouldRespondInRecorder
                    && ShortTranscriptionSkip.isShort(
                        text, isEnabled: isSkipShortEnhancementEnabled, wordThreshold: shortEnhancementWordThreshold)

                // Checked once: it reads the provider's key.
                let canEnhance =
                    resolvedEnhancementConfiguration.map { configuration in
                        configuration.isEnabled && enhancementService?.isConfigured(for: configuration) == true
                    } ?? false

                // A few words spoken over selected text are an instruction for it, so a short
                // transcript is skipped only when Accessibility reports no selection.
                var selectedTextOfShortTranscription: String?
                if isShortTranscription, canEnhance,
                    let resolvedEnhancementConfiguration,
                    !Task.isCancelled, !shouldCancel()
                {
                    selectedTextOfShortTranscription = await ShortTranscriptionSkip.selectionToRewrite(
                        with: text,
                        promptUsesSelectedText: resolvedEnhancementConfiguration.useSelectedTextContext,
                        readSelection: { await SelectedTextService.readSelectedText() }
                    )
                    if Task.isCancelled || shouldCancel() {
                        await finishCanceledTranscription()
                        return
                    }
                }
                let shouldSkipEnhancement = isShortTranscription && selectedTextOfShortTranscription == nil

                if let enhancementService,
                    let resolvedEnhancementConfiguration,
                    canEnhance,
                    !shouldSkipEnhancement
                {
                    if shouldCancel() {
                        await finishCanceledTranscription()
                        return
                    }

                    onStateChange(.enhancing)
                    let textForAI = text
                    do {
                        defer { cancelContextCapture() }
                        if Task.isCancelled || shouldCancel() {
                            await finishCanceledTranscription()
                            return
                        }
                        var selectedText = selectedTextOfShortTranscription
                        if selectedText == nil {
                            selectedText = await SelectedTextService.fetchSelectedText(
                                isEnabled: resolvedEnhancementConfiguration.useSelectedTextContext
                            )
                        }
                        if Task.isCancelled || shouldCancel() {
                            await finishCanceledTranscription()
                            return
                        }
                        if shouldRespondInRecorder {
                            await assistant.startResponse(textForAI, resolvedEnhancementConfiguration)
                        }
                        if Task.isCancelled || shouldCancel() {
                            await finishCanceledTranscription()
                            return
                        }
                        // Pick up OCR that finished during selection capture or response setup,
                        // without waiting for it. Clipboard text remains the recording-start snapshot.
                        var contextSnapshot = recordingContextSnapshot() ?? RecordingContextSnapshot()
                        contextSnapshot.selectedText = selectedText
                        transcription.aiEnhancementModelName =
                            resolvedEnhancementConfiguration.modelName
                            ?? resolvedEnhancementConfiguration.provider?.defaultModel
                        transcription.promptName = resolvedEnhancementConfiguration.prompt?.title
                        let enhancementResult = try await enhancementService.enhance(
                            textForAI,
                            configuration: resolvedEnhancementConfiguration,
                            contextSnapshot: contextSnapshot,
                            vocabulary: vocabulary
                        )
                        transcription.enhancedText = enhancementResult.text
                        transcription.promptName =
                            enhancementResult.promptName ?? resolvedEnhancementConfiguration.prompt?.title
                        transcription.enhancementDuration = enhancementResult.duration
                        transcription.aiRequestSystemMessage = enhancementResult.systemMessage
                        transcription.aiRequestUserMessage = enhancementResult.userMessage
                        finalText = enhancementResult.text
                    } catch {
                        let errorDescription = EnhancementFailureFormatter.description(for: error)
                        let failureMessage = EnhancementFailureFormatter.message(description: errorDescription)
                        transcription.enhancedText = failureMessage
                        responseError = errorDescription
                        await MainActor.run {
                            NotificationManager.shared.showNotification(
                                title: failureMessage,
                                type: .warning
                            )
                        }
                        if shouldCancel() {
                            await finishCanceledTranscription()
                            return
                        }
                    }
                }
            }

            transcription.transcriptionStatus = TranscriptionStatus.completed.rawValue
        } catch {
            vocabularyPreparation.finish()
            let errorDescription = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription

            let failureMessage = String(format: String(localized: "Transcription Failed: %@"), errorDescription)

            // Stay quiet for cancels, silent recordings and accidental taps.
            let recordedDuration = await AudioFileMetadata.duration(for: audioURL)
            let isAccidentalTap = recordedDuration < 0.5
            var isSilentRecording = false
            if case .noSpeechDetected? = error as? CloudTranscriptionError { isSilentRecording = true }
            if !shouldCancel(), !(error is CancellationError), !isSilentRecording, !isAccidentalTap {
                await MainActor.run {
                    NotificationManager.shared.showNotification(
                        title: failureMessage,
                        type: .error,
                        duration: 5.0
                    )
                }
            }

            transcription.text = failureMessage
            transcription.rawText = nil
            transcription.transcriptionStatus = TranscriptionStatus.failed.rawValue
        }

        func saveTranscriptionAndPostCompletion(targetApp: SessionMetricRecorder.TargetApp?) {
            var didInsertSessionMetric = false

            if transcription.transcriptionStatus == TranscriptionStatus.completed.rawValue {
                do {
                    didInsertSessionMetric = try SessionMetricRecorder.recordRecorderSession(
                        transcription: transcription,
                        model: model,
                        in: modelContext,
                        targetApp: targetApp
                    )
                } catch {
                    logger.error("Failed to record session metric: \(error, privacy: .public)")
                }
            } else {
                SessionMetricRecorder.recordOutcome(of: transcription, in: modelContext)
            }

            do {
                try modelContext.save()
                // Failed saves change the failure counts even without a session metric.
                if didInsertSessionMetric || transcription.transcriptionStatus != TranscriptionStatus.completed.rawValue {
                    DashboardStatsCache.statsDidChange()
                }
                NotificationCenter.default.post(name: .transcriptionCompleted, object: transcription)
            } catch {
                logger.error("Failed to save transcription: \(error, privacy: .public)")
            }
        }

        if shouldCancel() {
            await finishCanceledTranscription()
            return
        }

        let targetApp = await delivery.deliver(
            TranscriptionDelivery.Request(
                transcription: transcription,
                text: finalText,
                output: outputForDelivery ?? outputConfiguration(),
                responseConfig: responseConfig,
                responseError: responseError,
                isAssistantFollowUp: assistant.isFollowUp,
                sendAfterPaste: sendAfterPaste
            ),
            actions: TranscriptionDelivery.Actions(
                setState: onStateChange,
                dismiss: onDismiss,
                sendFollowUp: assistant.sendFollowUp,
                showResponse: assistant.showResponse,
                failResponse: assistant.failResponse
            )
        )

        saveTranscriptionAndPostCompletion(targetApp: targetApp)
    }

    private func metadata(for mode: ModeConfig?) -> (name: String?, emoji: String?) {
        guard let mode, mode.isEnabled else {
            return (nil, nil)
        }

        return (mode.name, mode.icon.value)
    }
}

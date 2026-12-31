import Foundation
import os

/// Retries a dictation once with a different downloaded Parakeet model when the transcript
/// came back empty but the recording contains audible activity.
@MainActor
struct EmptyTranscriptRecovery {
    /// On-device models tried, in order, after an empty transcript.
    static let retryModelNames = ["parakeet-ultra", "parakeet-tdt-0.6b-v3"]

    private let serviceRegistry: TranscriptionServiceRegistry
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "EmptyTranscriptRecovery")

    init(serviceRegistry: TranscriptionServiceRegistry) {
        self.serviceRegistry = serviceRegistry
    }

    /// Returns the recovered text, the model that produced it, and the retry duration.
    func recover(
        audioURL: URL,
        model: any TranscriptionModel,
        context: TranscriptionRequestContext,
        shouldCancel: () -> Bool
    ) async -> (text: String, model: any TranscriptionModel, duration: TimeInterval)? {
        guard
            let retryModel = Self.retryModel(
                excluding: model,
                language: context.language,
                isDownloaded: FluidAudioModelManager.isParakeetModelDownloaded(named:)
            )
        else { return nil }

        let activitySeconds: Double
        do {
            activitySeconds = try await Task.detached(priority: .userInitiated) {
                try AudioActivityProbe.audibleActivitySeconds(in: audioURL)
            }.value
        } catch {
            logger.error("Could not read recording for transcript recovery: \(error, privacy: .private)")
            return nil
        }
        guard activitySeconds >= AudioActivityProbe.retryThresholdSeconds, !shouldCancel() else { return nil }

        logger.notice(
            "Empty transcript with \(activitySeconds, format: .fixed(precision: 1), privacy: .public)s of audio activity. Retrying with \(retryModel.displayName, privacy: .public)."
        )

        let retryContext = TranscriptionRequestContext(
            language: Self.baseLanguage(from: context.language),
            prompt: context.prompt,
            vocabulary: context.vocabulary,
            zoomTextPolishingEnabled: context.zoomTextPolishingEnabled
        )
        let retriedText: String
        let retryStart = Date()
        do {
            retriedText = try await serviceRegistry.transcribe(audioURL: audioURL, model: retryModel, context: retryContext)
        } catch {
            logger.error("Empty transcript retry failed: \(error, privacy: .private)")
            return nil
        }
        let retryDuration = Date().timeIntervalSince(retryStart)

        guard !retriedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if activitySeconds >= AudioActivityProbe.warningThresholdSeconds, !shouldCancel() {
                NotificationManager.shared.showNotification(
                    title: String(localized: "The recording contains sound, but no text was recognized."),
                    type: .warning
                )
            }
            return nil
        }
        return (retriedText, retryModel, retryDuration)
    }

    /// A downloaded Parakeet model other than the one that returned nothing, and one that
    /// supports the requested language. Re-running the same model on the same audio would
    /// return nothing again.
    static func retryModel(
        excluding model: any TranscriptionModel,
        language: String?,
        isDownloaded: (String) -> Bool,
        models: [any TranscriptionModel] = TranscriptionModelRegistry.models
    ) -> (any TranscriptionModel)? {
        let baseLanguage = baseLanguage(from: language)
        for name in retryModelNames where name != model.name && isDownloaded(name) {
            guard let candidate = models.first(where: { $0.provider == .fluidAudio && $0.name == name }) else {
                continue
            }
            // Parakeet's language list includes "auto".
            if baseLanguage.map({ candidate.supportedLanguages[$0] != nil }) ?? true {
                return candidate
            }
        }
        return nil
    }

    private static func baseLanguage(from language: String?) -> String? {
        guard let language else { return nil }
        return language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first.map(String.init) ?? language
    }
}

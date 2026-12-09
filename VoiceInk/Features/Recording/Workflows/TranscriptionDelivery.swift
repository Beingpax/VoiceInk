import AppKit
import Foundation
import os

@MainActor
final class TranscriptionDelivery {
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscriptionDelivery")
    typealias StartPaste = @MainActor (String, RecordingDeliverySession?, FinishAndSendKey) -> Task<CursorPaster.PasteOutcome, Never>
    private let startPaste: StartPaste

    init(startPaste: StartPaste? = nil) {
        self.startPaste = startPaste ?? { text, session, sendKey in
            CursorPaster.startPasteAtCursor(text, deliverySession: session, sendKey: sendKey)
        }
    }

    struct Request {
        let transcription: Transcription
        let text: String?
        let output: OutputRuntimeConfiguration
        let responseConfig: EnhancementRuntimeConfiguration?
        let responseError: String?
        let isAssistantFollowUp: Bool
        let sendAfterPaste: Bool
        var deliverySession: RecordingDeliverySession? = nil
    }

    struct Actions {
        let setState: (RecordingState) -> Void
        let dismiss: () async -> Void
        let sendFollowUp: (String, Transcription) async -> Void
        let showResponse: (String, String?) async -> Void
        let failResponse: (String) async -> Void
    }

    /// Returns the app the text was delivered to, or nil when it stayed in VoiceInk.
    @discardableResult
    func deliver(_ request: Request, actions: Actions) async -> SessionMetricRecorder.TargetApp? {
        defer {
            let outcome: RecordingTimingTrace.Outcome = Task.isCancelled || request.deliverySession?.isCancelled == true
                ? .canceled : .skipped
            for phase in [RecordingTimingTrace.Phase.destinationReady, .clipboardSettled, .pasteCommandPosted] {
                request.deliverySession?.timing.mark(phase, outcome: outcome)
            }
        }
        guard !Task.isCancelled, request.deliverySession?.isCancelled != true else { return nil }
        guard request.transcription.transcriptionStatus == TranscriptionStatus.completed.rawValue else {
            if request.transcription.transcriptionStatus == TranscriptionStatus.failed.rawValue {
                request.deliverySession?.dictationFailed()
            }
            await actions.dismiss()
            return nil
        }

        if request.isAssistantFollowUp {
            await deliverFollowUp(request, actions: actions)
            return nil
        }

        if request.output.outputMode == .respond,
            request.responseConfig != nil || request.responseError != nil
        {
            await deliverResponse(request, actions: actions)
            return nil
        }

        if request.output.outputMode == .customCommand {
            return await deliverCustomCommand(request, actions: actions)
        }

        if let text = request.text {
            let sendKey = request.sendAfterPaste ? FinishAndSendSettings.selectedKey : request.output.autoSendKey
            return await paste(text, sendKey: sendKey, session: request.deliverySession, actions: actions)
        } else {
            await actions.dismiss()
            return nil
        }
    }

    private func deliverFollowUp(_ item: Request, actions: Actions) async {
        guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else {
            item.deliverySession?.dictationFailed()
            return
        }

        actions.setState(.enhancing)
        await actions.sendFollowUp(text, item.transcription)
    }

    private func deliverResponse(_ item: Request, actions: Actions) async {
        if let responseError = item.responseError {
            item.deliverySession?.dictationFailed()
            await actions.failResponse(String(format: String(localized: "Enhancement failed: %@"), responseError))
        } else if let text = item.text,
            item.responseConfig != nil
        {
            await actions.showResponse(text, item.transcription.aiRequestSystemMessage)
        } else {
            item.deliverySession?.dictationFailed()
            await actions.failResponse(String(localized: "No response was generated."))
        }
    }

    private func deliverCustomCommand(_ item: Request, actions: Actions) async -> SessionMetricRecorder.TargetApp? {
        guard let text = item.text else {
            notifyCustomCommandFailure(CustomCommandDeliveryError.noTextToDeliver)
            item.deliverySession?.dictationFailed()
            await actions.dismiss()
            return nil
        }

        guard let customCommand = item.output.customCommand,
            let command = customCommand.trimmedCommand
        else {
            notifyCustomCommandFailure(CustomCommandDeliveryError.commandNotConfigured)
            item.deliverySession?.dictationFailed()
            await actions.dismiss()
            return nil
        }

        let finishAndSendKey: FinishAndSendKey = item.sendAfterPaste ? FinishAndSendSettings.selectedKey : .none
        await actions.dismiss()

        let target = PasteApplication.frontmost
        let task = Task {
            await runCustomCommand(
                command: command, commandText: text, finishAndSendKey: finishAndSendKey,
                target: target, session: item.deliverySession
            )
        }
        item.deliverySession?.own(task)
        let succeeded = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        // Same as paste: credit the app that was in front when the command ran.
        return succeeded ? Self.targetApp(target) : nil
    }

    private func runCustomCommand(
        command: String, commandText: String, finishAndSendKey: FinishAndSendKey,
        target: PasteApplication?, session: RecordingDeliverySession?
    ) async -> Bool {
        guard !Task.isCancelled, session?.isCancelled != true else { return false }
        let startTime = Date()
        logger.notice("Custom command started")

        do {
            let result = try await CustomCommandDeliveryRunner.run(
                command: command,
                timeout: 10,
                context: CustomCommandDeliveryContext(transcript: commandText)
            )

            let duration = Date().timeIntervalSince(startTime)
            let stdoutBytes = result.stdout.utf8.count
            let stderrBytes = result.stderr.utf8.count

            if !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                logger.notice(
                    "Custom command stdout bytes=\(stdoutBytes, privacy: .public): \(result.stdout, privacy: .public)")
            }

            if !result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                logger.notice(
                    "Custom command succeeded with stderr duration=\(Self.formattedDuration(duration), privacy: .public)s stdoutBytes=\(stdoutBytes, privacy: .public) stderrBytes=\(stderrBytes, privacy: .public): \(result.stderr, privacy: .public)"
                )
            } else {
                logger.notice(
                    "Custom command succeeded duration=\(Self.formattedDuration(duration), privacy: .public)s stdoutBytes=\(stdoutBytes, privacy: .public) stderrBytes=\(stderrBytes, privacy: .public)"
                )
            }

            if finishAndSendKey.isEnabled {
                // Let the target app finish pasting before sending.
                try await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled, session?.isCancelled != true,
                    let target, target == PasteApplication.frontmost, target.runningApplication != nil
                else { return true }
                CursorPaster.performSendKey(finishAndSendKey)
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            notifyCustomCommandFailure(error, duration: Date().timeIntervalSince(startTime))
            if !Task.isCancelled { session?.dictationFailed() }
            return false
        }
    }

    private func notifyCustomCommandFailure(_ error: Error, duration: TimeInterval? = nil) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        if let duration {
            logger.error(
                "Custom command failed duration=\(Self.formattedDuration(duration), privacy: .public)s: \(message, privacy: .public)"
            )
        } else {
            logger.error("Custom command failed: \(message, privacy: .public)")
        }
    }

    private static func formattedDuration(_ duration: TimeInterval) -> String {
        String(format: "%.3f", duration)
    }

    private func paste(
        _ text: String, sendKey: FinishAndSendKey, session: RecordingDeliverySession?, actions: Actions
    ) async -> SessionMetricRecorder.TargetApp? {
        // An empty transcript is a failed dictation, not a lone trailing space.
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            session?.dictationFailed()
            await actions.dismiss()
            return nil
        }
        let appendSpace = UserDefaults.standard.bool(forKey: "AppendTrailingSpace")
        let pastedText = text + (appendSpace ? " " : "")
        await actions.dismiss()
        guard !Task.isCancelled, session?.isCancelled != true else { return nil }

        let pasteTask = startPaste(pastedText, session, sendKey)
        let outcome = await withTaskCancellationHandler {
            await pasteTask.value
        } onCancel: {
            pasteTask.cancel()
        }
        guard !Task.isCancelled else { return nil }
        session?.pasteFinished(outcome.result)
        return outcome.result.didPostPasteCommand ? Self.targetApp(outcome.target) : nil
    }

    /// The app that received the text, unless it is VoiceInk itself. Needs no permission and never blocks.
    private static func targetApp(_ application: PasteApplication?) -> SessionMetricRecorder.TargetApp? {
        guard let app = application?.runningApplication,
            let bundleID = app.bundleIdentifier,
            !bundleID.isEmpty,
            bundleID != Bundle.main.bundleIdentifier
        else {
            return nil
        }

        let name = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return SessionMetricRecorder.TargetApp(bundleID: bundleID, name: name.isEmpty ? bundleID : name)
    }
}

import AppKit
import SwiftUI

@MainActor
struct RecoveryPaste {
    private(set) var session: RecordingDeliverySession?

    mutating func begin(target: PasteApplication) -> RecordingDeliverySession? {
        guard session == nil else { return nil }
        let attempt = RecordingDeliverySession(destination: .originalApplication(target))
        session = attempt
        return attempt
    }

    mutating func finish(_ result: CursorPaster.PasteResult) {
        guard session?.hasCommittedOutput == false else { return }
        if result == .commandNotPosted || result == .targetUnavailable { session = nil }
    }
}

struct RecoveryOffer {
    enum Reason { case recognition, enhancement, paste }
    let reason: Reason
    let original: String?
    let text: String?
    let target: PasteApplication?

    init?(failed: Bool, enhancementFailed: Bool, paste: CursorPaster.PasteResult?,
          original: String, result: String?, destination: PasteDestination) {
        guard paste != .cancelled else { return nil }
        let failed = failed || original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let usableResult = result.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        if failed { reason = .recognition }
        else if enhancementFailed || (result != nil && usableResult == nil) { reason = .enhancement }
        else if paste == .commandNotPosted || paste == .targetUnavailable || paste == .commandPartiallyPosted {
            reason = .paste
        } else { return nil }
        self.original = failed || original.isEmpty ? nil : original
        text = failed ? nil : usableResult ?? self.original
        if case .originalApplication(let app) = destination, paste != .commandPosted, paste != .commandPartiallyPosted {
            target = app
        } else {
            target = nil
        }
    }

    func canRetryRecognition(_ provider: ModelProvider) -> Bool {
        reason == .recognition && provider != .cartesia
    }

    func canPaste(frontmost: PasteApplication?) -> Bool {
        target != nil && target == frontmost
    }
}

@MainActor
final class DictationRecovery: NSObject {
    private var panel: NSPanel?
    private var expiry: Task<Void, Never>?

    @objc func dismiss() {
        expiry?.cancel()
        expiry = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    func show(_ offer: RecoveryOffer, engine: VoiceInkEngine, url: URL,
              configuration: TranscriptionRuntimeConfiguration?, enhancement: EnhancementRuntimeConfiguration?) {
        dismiss()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 430, height: 190),
                            styleMask: [.nonactivatingPanel, .titled, .closable], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.title = String(localized: "Recover Dictation")
        if let button = panel.standardWindowButton(.closeButton) {
            button.target = self
            button.action = #selector(dismiss)
            button.setAccessibilityLabel(String(localized: "Dismiss"))
            button.keyEquivalent = "\u{1b}"
            button.keyEquivalentModifierMask = []
        }
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RecoveryView(
            offer: offer, engine: engine, url: url, configuration: configuration,
            enhancement: enhancement, close: { [weak self] in self?.dismiss() }))
        if let frame = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - 215, y: frame.minY + 36))
        }
        self.panel = panel
        panel.orderFrontRegardless()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(120)) } catch { return }
            self?.dismiss()
        }
    }
}

private struct RecoveryView: View {
    let offer: RecoveryOffer
    let engine: VoiceInkEngine
    let url: URL
    let configuration: TranscriptionRuntimeConfiguration?
    let enhancement: EnhancementRuntimeConfiguration?
    let close: () -> Void
    @State private var copyFallback: String?
    @State private var recovered: String?
    @State private var work: Task<Void, Never>?
    @State private var message: String?
    @State private var pasteAttempt = RecoveryPaste()

    private var title: String {
        if recovered != nil { return String(localized: "Recovered text") }
        switch offer.reason {
        case .recognition: return String(localized: "Transcription failed")
        case .enhancement: return String(localized: "Enhancement failed")
        case .paste: return String(localized: "Paste incomplete")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if work != nil { ProgressView().controlSize(.small) }
            }
            Text(message ?? recovered ?? offer.text ?? configuration?.model.displayName ?? String(localized: "Choose a model to transcribe this recording."))
                .lineLimit(3).foregroundStyle(.secondary)
            Spacer()
            HStack {
                if offer.reason == .enhancement, let enhancement, let original = offer.original,
                    let service = engine.enhancementService {
                    Button("Retry AI") {
                        run {
                            try await engine.residency.withRetainedAudio {
                                try await service.enhance(original, configuration: enhancement).text
                            }
                        }
                    }.help("Retry with the same provider without captured context")
                } else if let configuration, offer.canRetryRecognition(configuration.model.provider) {
                    Button("Retry") { retry(configuration.model) }
                        .help(configuration.model.displayName)
                }
                Menu("Change Model") {
                    ForEach(engine.transcriptionModelManager.installedTranscriptionModels,
                            id: \.selectionKey) { model in
                        Button(model.displayName) { retry(model) }
                    }
                }.fixedSize()
                if let text = copyFallback ?? recovered ?? offer.text {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        close()
                    }
                }
            }.disabled(work != nil)
            if offer.target != nil && pasteAttempt.session == nil {
                HStack {
                    if let original = offer.original {
                        Button("Paste Original") { paste(original) }
                    }
                    if let text = recovered ?? offer.text, text != offer.original {
                        Button("Paste Result") { paste(text) }
                    }
                }.disabled(work != nil)
            }
        }
        .padding(16)
        .onDisappear {
            work?.cancel()
            pasteAttempt.session?.cancelBeforeOutput()
        }
    }

    private func retry(_ model: any TranscriptionModel) {
        run { try await engine.transcribeRetainedAudio(url, model: model, context: configuration?.requestContext ?? .currentDefaults) }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> String) {
        message = nil
        copyFallback = nil
        work = Task { @MainActor in
            defer { work = nil }
            do {
                let text = try await operation()
                guard !Task.isCancelled else { return }
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    message = String(localized: "No text returned.")
                } else { recovered = text }
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    private func paste(_ text: String) {
        guard offer.canPaste(frontmost: .frontmost), let target = offer.target,
            let session = pasteAttempt.begin(target: target) else {
            message = String(localized: "Return to the original app first.")
            return
        }
        work = Task { @MainActor in
            defer { work = nil }
            guard !Task.isCancelled else { return }
            let result = await CursorPaster.startPasteAtCursor(text, deliverySession: session, isRecovery: true).value
            if result.result.didPostPasteCommand { close() }
            else {
                pasteAttempt.finish(result.result)
                copyFallback = text
                message = String(localized: "Could not paste. Copy the text instead.")
            }
        }
    }
}

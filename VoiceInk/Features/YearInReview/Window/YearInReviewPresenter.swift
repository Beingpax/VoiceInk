import AppKit
import OSLog
import SwiftData
import SwiftUI

@MainActor
@Observable
final class YearInReviewPresenter {
    static let shared = YearInReviewPresenter()
    nonisolated static let exportFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("VoiceInk Year in Review", isDirectory: true)

    private(set) var isPreparing = false
    @ObservationIgnored private var window: YearInReviewWindow?
    @ObservationIgnored private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "YearInReview")

    private init() {}

    func present(year: Int, container: ModelContainer) {
        guard !isPreparing, window == nil else { return }
        let source = NSApp.currentEvent?.type == .leftMouseUp ? NSEvent.mouseLocation : nil
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        isPreparing = true
        // Pictures shared last time.
        try? FileManager.default.removeItem(at: Self.exportFolder)
        Task {
            defer { isPreparing = false }
            do {
                guard let data = try await YearInReviewLoader.load(year: year, from: container), data.totalWords > 0 else {
                    throw YearInReviewRenderingError.unavailable
                }
                let renderer = try await Task.detached(priority: .userInitiated) {
                    try YearInReviewRenderer(story: YearInReviewStory(data: data))
                }.value
                guard let screen else { return }
                show(renderer, on: screen, from: source)
            } catch {
                logger.error("Couldn't open the year in review: \(error.localizedDescription, privacy: .public)")
                let alert = NSAlert()
                alert.messageText = String(localized: "Couldn’t open your year")
                alert.informativeText = String(localized: "Please try again in a moment.")
                alert.runModal()
            }
        }
    }

    private func show(_ renderer: YearInReviewRenderer, on screen: NSScreen, from source: NSPoint?) {
        let workspace = NSWorkspace.shared
        let model = YearInReviewModel(
            story: renderer.story, renderer: renderer,
            isCalm: workspace.accessibilityDisplayShouldReduceMotion || workspace.isVoiceOverEnabled)
        let window = YearInReviewWindow(model: model, screen: screen, source: source) { [weak self] in
            self?.finish()
        }
        model.onClose = { [weak window] in window?.dismiss() }
        self.window = window
        AppPresentationPolicy.activateForUserFacingWindow()
        window.open()
    }

    private func finish() {
        // Keep the shared picture, AirDrop may still be sending it.
        window = nil
        AppPresentationPolicy.restoreAccessoryIfNeededAfterUserFacingWindowClosed()
    }
}

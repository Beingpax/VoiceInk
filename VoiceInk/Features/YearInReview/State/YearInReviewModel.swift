import Observation
import SwiftUI

@MainActor
@Observable
final class YearInReviewModel {
    let story: YearInReviewStory
    let renderer: YearInReviewRenderer
    /// Reduce Motion or VoiceOver is on.
    let isCalm: Bool

    private(set) var index = 0
    /// Changes whenever a scene starts, even a repeat.
    private(set) var visit = 0
    private(set) var isPlaying: Bool
    private(set) var showsControls = true
    var isSharing = false
    var isSoundOn: Bool {
        didSet {
            UserDefaults.standard.set(isSoundOn, forKey: Self.soundKey)
            sound.setEnabled(isSoundOn, shape: scene.shape)
        }
    }

    private static let soundKey = "yearInReviewSoundEnabled"

    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored private let sound = YearInReviewSound()
    /// 0 to 1. Changes every frame, so it isn't observed.
    @ObservationIgnored private(set) var sceneProgress = 0.0
    @ObservationIgnored private var sceneDuration: TimeInterval
    @ObservationIgnored private var hideControls: Task<Void, Never>?

    init(story: YearInReviewStory, renderer: YearInReviewRenderer, isCalm: Bool) {
        self.story = story
        self.renderer = renderer
        self.isCalm = isCalm
        isPlaying = !isCalm
        sceneDuration = story.scenes[0].duration
        // Off by default with VoiceOver.
        isSoundOn = UserDefaults.standard.object(forKey: Self.soundKey) as? Bool ?? !NSWorkspace.shared.isVoiceOverEnabled
    }

    func start() {
        sound.setEnabled(isSoundOn, shape: scene.shape)
        wake()
    }

    var scenes: [YearInReviewScene] { story.scenes }
    var scene: YearInReviewScene { story.scenes[index] }
    var isLast: Bool { index == story.scenes.count - 1 }

    func go(to target: Int) {
        let target = min(max(target, 0), scenes.count - 1)
        guard target != index || target == 0 else { return }
        index = target
        visit += 1
        sceneProgress = 0
        let scene = scene
        sceneDuration = scene.duration
        sound.play(scene.shape)
        let count = scene.count.map { $0.formatted() + " " } ?? ""
        let labels = scene.labels.filter(\.isProminent).map(\.text).joined(separator: ", ")
        AccessibilityNotification.Announcement("\(count)\(scene.title) \(scene.detail) \(labels)").post()
    }

    func advance() { go(to: index + 1) }
    func goBack() { go(to: index - 1) }

    func togglePlaying() {
        if isLast {
            replay()
        } else {
            isPlaying.toggle()
        }
    }

    func replay() {
        isPlaying = !isCalm
        go(to: 0)
    }

    func tick(_ seconds: TimeInterval) {
        guard isPlaying, !isLast, !isSharing else { return }
        sceneProgress = min(sceneProgress + seconds / sceneDuration, 1)
        if sceneProgress >= 1 { advance() }
    }

    func wake() {
        if !showsControls { showsControls = true }
        hideControls?.cancel()
        hideControls = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, !self.isSharing, !self.isLast else { return }
            self.showsControls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    /// Ends just before the window closes.
    func fadeOut() { sound.fadeOut(over: isCalm ? 0.15 : 0.5) }

    func stop() {
        sound.stop()
        hideControls?.cancel()
        hideControls = nil
        onClose = {}
    }
}

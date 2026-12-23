import AppKit
import SwiftUI

final class YearInReviewWindow: NSWindow {
    private let model: YearInReviewModel
    private let source: NSPoint?
    private var onFinish: (() -> Void)?
    private var isDismissing = false
    private var savedPresentation: NSApplication.PresentationOptions?

    init(model: YearInReviewModel, screen: NSScreen, source: NSPoint?, onFinish: @escaping () -> Void) {
        self.model = model
        self.source = source
        self.onFinish = onFinish
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        title = String(localized: "Your \(String(model.story.data.year)) in VoiceInk")
        setAccessibilitySubrole(.standardWindow)

        let content = NSHostingView(rootView: YearInReviewView(model: model))
        content.sizingOptions = []
        content.wantsLayer = true
        contentView = content
        setFrame(screen.frame, display: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// Fills the screen again when a display is unplugged or resized.
    @objc private func screensChanged() {
        guard !isDismissing, let screen = screen ?? NSScreen.main, frame != screen.frame else { return }
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // Lets the window cover the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // MARK: - Opening and closing

    func open() {
        makeKeyAndOrderFront(nil)
        if model.isCalm {
            alphaValue = 0
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; animator().alphaValue = 1 }
            isOpaque = true
        } else {
            grow(from: 0.001, to: 1, duration: 1.1) { [weak self] in
                // Closing early uses its own mask.
                guard let self, !self.isDismissing else { return }
                self.contentView?.layer?.mask = nil
                self.isOpaque = true
            }
        }
    }

    func dismiss() {
        guard !isDismissing else { return }
        isDismissing = true
        isOpaque = false
        model.fadeOut()
        if model.isCalm {
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.2
                animator().alphaValue = 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated { self?.finish() }
            }
        } else {
            grow(from: 1, to: 0.001, duration: 0.6) { [weak self] in self?.finish() }
        }
    }

    private func finish() {
        restorePresentation()
        orderOut(nil)
        model.stop()
        contentView = nil
        onFinish?()
        onFinish = nil
    }

    private func grow(from: CGFloat, to: CGFloat, duration: CFTimeInterval, completion: @escaping () -> Void) {
        guard let layer = contentView?.layer else { return completion() }
        let bounds = layer.bounds
        var center = CGPoint(x: bounds.midX, y: bounds.midY)
        if let source, frame.contains(source) {
            center = CGPoint(x: source.x - frame.minX, y: source.y - frame.minY)
            if layer.isGeometryFlipped || contentView?.isFlipped == true { center.y = bounds.height - center.y }
        }
        let radius = hypot(max(center.x, bounds.width - center.x), max(center.y, bounds.height - center.y))
        func circle(_ scale: CGFloat) -> CGPath {
            CGPath(
                ellipseIn: CGRect(x: center.x, y: center.y, width: 0, height: 0).insetBy(dx: -radius * scale, dy: -radius * scale),
                transform: nil)
        }
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = circle(to)
        layer.mask = mask

        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = circle(from)
        animation.toValue = circle(to)
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        mask.add(animation, forKey: "grow")
        CATransaction.commit()
    }

    // MARK: - Menu bar

    override func becomeKey() {
        super.becomeKey()
        guard !isDismissing, savedPresentation == nil else { return }
        savedPresentation = NSApp.presentationOptions
        NSApp.presentationOptions = [.autoHideMenuBar, .autoHideDock]
    }

    override func resignKey() {
        super.resignKey()
        restorePresentation()
    }

    private func restorePresentation() {
        guard let savedPresentation else { return }
        NSApp.presentationOptions = savedPresentation
        self.savedPresentation = nil
    }

    // MARK: - Keys

    override func cancelOperation(_ sender: Any?) {
        if model.isSharing {
            model.isSharing = false
        } else {
            dismiss()
        }
    }

    override func keyDown(with event: NSEvent) {
        guard !model.isSharing else { return super.keyDown(with: event) }
        model.wake()
        switch event.specialKey {
        case .rightArrow?, .downArrow?: model.advance()
        case .leftArrow?, .upArrow?: model.goBack()
        default:
            switch event.charactersIgnoringModifiers {
            case " ": model.togglePlaying()
            case "m": model.isSoundOn.toggle()
            default: super.keyDown(with: event)
            }
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" {
            dismiss()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

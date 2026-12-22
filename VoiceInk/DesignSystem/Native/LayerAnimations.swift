import AppKit
import QuartzCore
import SwiftUI

/// Endless decorative loops run in Core Animation: the render server drives them, so the app does no work
/// per frame, and a hidden window costs nothing.
enum LayerMotion {
    /// Slow, soft loops look the same at 30 fps, at a fraction of the compositor's work at 120–144 Hz.
    static let ambientFrameRate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    /// Small, fast motion such as a spinner.
    static let smoothFrameRate = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    static func loop(
        keyPath: String,
        from: Any,
        to: Any,
        duration: CFTimeInterval,
        autoreverses: Bool,
        timing: CAMediaTimingFunctionName,
        frameRate: CAFrameRateRange
    ) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.autoreverses = autoreverses
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: timing)
        animation.preferredFrameRateRange = frameRate
        // AppKit can strip animations when a view leaves its window; each view adds its loop back on return.
        animation.isRemovedOnCompletion = false
        return animation
    }

    /// True when two loops would play identically, so a running one can be kept.
    static func sameLoop(_ current: CABasicAnimation?, _ new: CABasicAnimation) -> Bool {
        guard let current else { return false }
        return current.keyPath == new.keyPath
            && (current.fromValue as? NSNumber) == (new.fromValue as? NSNumber)
            && (current.toValue as? NSNumber) == (new.toValue as? NSNumber)
            && current.duration == new.duration
            && current.autoreverses == new.autoreverses
            && current.preferredFrameRateRange == new.preferredFrameRateRange
    }

    static func cgColor(_ color: Color, in environment: EnvironmentValues) -> CGColor {
        color.resolve(in: environment).cgColor
    }

    /// Layers created by hand start at 1x; Apple asks apps to match them to the screen they are drawn on.
    static func matchBackingScale(of layers: [CALayer], in view: NSView) {
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        withoutActions { layers.forEach { $0.contentsScale = scale } }
    }

    /// Changes layer geometry without implicit animations.
    static func withoutActions(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }
}

// MARK: - Pulse

extension View {
    /// Fades the view between two opacities forever in Core Animation. The view is laid out in its own SwiftUI root.
    func layerPulse(
        from: Float,
        to: Float,
        duration: CFTimeInterval,
        frameRate: CAFrameRateRange = LayerMotion.ambientFrameRate
    ) -> some View {
        LayerPulse(content: self, from: from, to: to, duration: duration, frameRate: frameRate)
    }
}

private struct LayerPulse<Content: View>: NSViewRepresentable {
    let content: Content
    let from: Float
    let to: Float
    let duration: CFTimeInterval
    let frameRate: CAFrameRateRange

    final class PulseView: NSView {
        let host: NSHostingController<Content>
        var pulse: CABasicAnimation?

        init(content: Content) {
            host = NSHostingController(rootView: content)
            host.sizingOptions = []
            super.init(frame: .zero)
            wantsLayer = true
            host.view.autoresizingMask = [.width, .height]
            host.view.frame = bounds
            addSubview(host.view)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { start() }
        }

        /// Swaps in a new loop only when its timing changed, so updates don't restart the fade.
        func setPulse(_ new: CABasicAnimation) {
            guard !LayerMotion.sameLoop(pulse, new) else { return }
            pulse = new
            if window != nil { start() }
        }

        func start() {
            guard let layer, let pulse else { return }
            layer.opacity = pulse.fromValue as? Float ?? 1
            layer.add(pulse, forKey: "pulse")
        }
    }

    func makeNSView(context: Context) -> PulseView {
        PulseView(content: content)
    }

    func updateNSView(_ view: PulseView, context: Context) {
        view.host.rootView = content
        view.setPulse(LayerMotion.loop(
            keyPath: "opacity", from: from, to: to, duration: duration,
            autoreverses: true, timing: .easeInEaseOut, frameRate: frameRate
        ))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PulseView, context: Context) -> CGSize? {
        nsView.host.sizeThatFits(in: CGSize(width: proposal.width ?? .infinity, height: proposal.height ?? .infinity))
    }
}

// MARK: - Rotating gradient stroke

/// An `AngularGradient` stroke whose angle turns forever, drawn and turned by Core Animation.
struct LayerRotatingGradientStroke<S: InsettableShape>: NSViewRepresentable {
    let shape: S
    let colors: [Color]
    let lineWidth: CGFloat
    /// Matches `strokeBorder` when true and `stroke` when false.
    var insideShape = false
    /// One turn, in seconds.
    let period: CFTimeInterval
    var frameRate: CAFrameRateRange = LayerMotion.ambientFrameRate

    final class StrokeView: NSView {
        let container = CALayer()
        let gradient = CAGradientLayer()
        let strokeMask = CAShapeLayer()
        var path: (CGRect) -> CGPath = { CGPath(rect: $0, transform: nil) }
        var spin: CABasicAnimation?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            // Top-left origin, as in SwiftUI: the gradient runs clockwise from the trailing edge.
            container.isGeometryFlipped = true
            gradient.type = .conic
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            strokeMask.fillColor = nil
            strokeMask.strokeColor = NSColor.black.cgColor
            container.mask = strokeMask
            container.addSublayer(gradient)
            layer?.addSublayer(container)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            LayerMotion.matchBackingScale(of: [container, gradient, strokeMask], in: self)
            if window != nil, let spin { gradient.add(spin, forKey: "spin") }
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            LayerMotion.matchBackingScale(of: [container, gradient, strokeMask], in: self)
        }

        override func layout() {
            super.layout()
            LayerMotion.withoutActions {
                container.frame = bounds
                strokeMask.frame = bounds
                strokeMask.path = path(bounds)
                // A square that covers the whole shape at every angle.
                let side = hypot(bounds.width, bounds.height)
                gradient.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                gradient.position = CGPoint(x: bounds.midX, y: bounds.midY)
            }
            if window != nil, let spin, gradient.animation(forKey: "spin") == nil {
                gradient.add(spin, forKey: "spin")
            }
        }

        /// Swaps in a new loop only when its timing changed, so updates don't restart the turn.
        func setSpin(_ new: CABasicAnimation) {
            guard !LayerMotion.sameLoop(spin, new) else { return }
            spin = new
            if window != nil { gradient.add(new, forKey: "spin") }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> StrokeView {
        StrokeView(frame: .zero)
    }

    func updateNSView(_ view: StrokeView, context: Context) {
        view.setSpin(LayerMotion.loop(
            keyPath: "transform.rotation.z", from: 0, to: 2 * Double.pi, duration: period,
            autoreverses: false, timing: .linear, frameRate: frameRate
        ))
        if insideShape {
            let inset = shape.inset(by: lineWidth / 2)
            view.path = { inset.path(in: $0).cgPath }
        } else {
            let shape = shape
            view.path = { shape.path(in: $0).cgPath }
        }
        LayerMotion.withoutActions {
            view.strokeMask.lineWidth = lineWidth
            view.gradient.colors = colors.map { LayerMotion.cgColor($0, in: context.environment) }
        }
        view.needsLayout = true
    }
}

// MARK: - Spinner

/// A trimmed circle that turns once a second, like `Circle().trim(from:to:).stroke(...)` with a linear spin.
struct LayerSpinner: NSViewRepresentable {
    let color: Color
    var lineWidth: CGFloat = 1.5
    var trim: ClosedRange<CGFloat> = 0.1...0.9
    var period: CFTimeInterval = 1
    var isSpinning = true

    final class SpinnerView: NSView {
        let container = CALayer()
        let arc = CAShapeLayer()
        var spin: CABasicAnimation?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            // Top-left origin, as in SwiftUI: a positive turn is clockwise.
            container.isGeometryFlipped = true
            arc.fillColor = nil
            arc.lineCap = .butt
            container.addSublayer(arc)
            layer?.addSublayer(container)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            LayerMotion.matchBackingScale(of: [container, arc], in: self)
            if window != nil, let spin { arc.add(spin, forKey: "spin") }
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            LayerMotion.matchBackingScale(of: [container, arc], in: self)
        }

        override func layout() {
            super.layout()
            LayerMotion.withoutActions {
                container.frame = bounds
                arc.frame = bounds
                arc.path = Circle().path(in: bounds).cgPath
            }
        }

        /// Swaps in a new loop only when its timing changed, so updates don't restart the turn.
        func setSpin(_ new: CABasicAnimation?) {
            guard let new else {
                spin = nil
                arc.removeAnimation(forKey: "spin")
                return
            }
            guard !LayerMotion.sameLoop(spin, new) else { return }
            spin = new
            if window != nil { arc.add(new, forKey: "spin") }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> SpinnerView {
        SpinnerView(frame: .zero)
    }

    func updateNSView(_ view: SpinnerView, context: Context) {
        view.setSpin(isSpinning ? LayerMotion.loop(
            keyPath: "transform.rotation.z", from: 0, to: 2 * Double.pi, duration: period,
            autoreverses: false, timing: .linear, frameRate: LayerMotion.smoothFrameRate
        ) : nil)
        LayerMotion.withoutActions {
            view.arc.strokeColor = LayerMotion.cgColor(color, in: context.environment)
            view.arc.lineWidth = lineWidth
            view.arc.strokeStart = trim.lowerBound
            view.arc.strokeEnd = trim.upperBound
        }
    }
}

import MetalKit
import SwiftUI

struct YearInReviewStage: NSViewRepresentable {
    let model: YearInReviewModel
    /// Passed in so SwiftUI updates the view when they change.
    let visit: Int
    let isPlaying: Bool
    let isCovered: Bool

    func makeNSView(context: Context) -> YearInReviewStageView { YearInReviewStageView(model: model) }

    func updateNSView(_ view: YearInReviewStageView, context: Context) { view.setCovered(isCovered) }

    static func dismantleNSView(_ view: YearInReviewStageView, coordinator: ()) { view.stop() }
}

/// A text layer always draws from its top edge, so the pill is a layer of its own.
final class YearInReviewPill: CALayer {
    let text = CATextLayer()

    override init() {
        super.init()
        actions = ["position": NSNull(), "bounds": NSNull(), "cornerRadius": NSNull()]
        zPosition = 1
        addSublayer(text)
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func fitText() {
        bounds.size = CGSize(width: text.bounds.width + 22, height: text.bounds.height + 10)
        cornerRadius = bounds.height / 2
        text.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}

/// Critically damped spring.
private struct Spring<Value: SIMD> where Value.Scalar == Float {
    var value: Value
    private var speed = Value.zero

    init(_ value: Value) { self.value = value }

    mutating func move(to target: Value, seconds: Float, stiffness: Float) {
        let gap = value - target, step = (speed + gap * stiffness) * seconds, fade = exp(-stiffness * seconds)
        speed = (speed - step * stiffness) * fade
        value = target + (gap + step) * fade
    }

    mutating func jump(to target: Value) { (value, speed) = (target, .zero) }
}

final class YearInReviewStageView: NSView, MTKViewDelegate {
    private static let maximumPixels: CGFloat = 3_700_000
    private static let restDelay: CFTimeInterval = 120

    private let model: YearInReviewModel
    private let metalView: MTKView
    private var labels: [(layer: CATextLayer, position: SIMD3<Float>, isProminent: Bool)] = []
    private let dayLabel = YearInReviewPill()
    private let city: YearInReviewCity

    private var isCovered = false
    private var isStopped = false
    private var resolution: CGFloat = 1
    private var maximumFrameRate = 120
    private var framesSinceChange = 0
    private var lastFrame: CFTimeInterval = 0
    private var lastActivity = CACurrentMediaTime()
    private var lastScroll: CFTimeInterval = 0
    private var shownVisit = -1

    private var time: Float = 0
    private var progress: Float = 1
    private var shapes: (from: YearInReviewShape, to: YearInReviewShape)
    private var interrupted: (from: YearInReviewShape, progress: Float)?
    /// Yaw, pitch, distance, horizontal shift.
    private var view: Spring<SIMD4<Float>>
    /// Tint, exposure, lift, daylight, true color.
    private var look: Spring<SIMD8<Float>>
    private var frameTime = 1.0 / 60
    private var orbit = SIMD2<Float>()
    private var spin: Float = 0
    private var parallax = Spring(SIMD2<Float>())
    private var pointer: SIMD2<Float>?
    private var smoothPointer: SIMD2<Float>?
    private var isDragging = false
    private var isDark = true
    private var hasTurnedPage = false
    private var highlightedDay = -1

    init(model: YearInReviewModel) {
        self.model = model
        city = YearInReviewCity(model.story.data)
        metalView = MTKView(frame: .zero, device: model.renderer.device)
        shapes = (model.scene.shape, model.scene.shape)
        view = Spring(model.scene.camera)
        look = Spring(.zero)
        super.init(frame: .zero)
        wantsLayer = true

        metalView.colorPixelFormat = YearInReviewRenderer.pixelFormat
        metalView.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalView.autoResizeDrawable = false
        metalView.delegate = self
        metalView.autoresizingMask = [.width, .height]
        addSubview(metalView)
        setAccessibilityHidden(true)

        style(dayLabel.text, size: 14)
        dayLabel.opacity = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setCovered(_ covered: Bool) {
        isCovered = covered
        lastActivity = CACurrentMediaTime()
        updatePause()
    }

    func stop() {
        isStopped = true
        metalView.isPaused = true
        metalView.delegate = nil
        metalView.releaseDrawables()
        NotificationCenter.default.removeObserver(self)
    }

    private func updatePause() {
        let isVisible = window?.occlusionState.contains(.visible) ?? false
        let isResting = !model.isPlaying || model.isLast
            ? CACurrentMediaTime() - lastActivity > Self.restDelay : false
        let shouldPause = isStopped || isCovered || !isVisible || isResting
        guard metalView.isPaused != shouldPause else { return }
        lastFrame = 0
        metalView.isPaused = shouldPause
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged), name: NSWindow.didChangeScreenNotification, object: window)
        updateFrameRate()
        updateColors()
        updateDrawableSize()
        updatePause()
    }

    /// The screen may be unknown until the window shows.
    @objc private func occlusionChanged() {
        updateFrameRate()
        updatePause()
    }

    @objc private func screenChanged() { updateFrameRate() }

    private func updateFrameRate() {
        let screenRate = max(window?.screen?.maximumFramesPerSecond ?? 60, 60)
        let rate = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : min(screenRate, maximumFrameRate)
        if metalView.preferredFramesPerSecond != rate { metalView.preferredFramesPerSecond = rate }
    }

    override func layout() {
        super.layout()
        metalView.frame = bounds
        updateDrawableSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
        let scale = window?.backingScaleFactor ?? 2
        labels.forEach { $0.layer.contentsScale = scale }
        dayLabel.text.contentsScale = scale
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 2
        var size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        guard size.width > 0, size.height > 0 else { return }
        let fit = min(1, sqrt(Self.maximumPixels / (size.width * size.height))) * resolution
        size = CGSize(width: (size.width * fit).rounded(), height: (size.height * fit).rounded())
        if metalView.drawableSize != size { metalView.drawableSize = size }
    }

    // MARK: - Frames

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in metalView: MTKView) {
        guard !isStopped, bounds.width > 0 else { return }
        let now = CACurrentMediaTime()
        let measured = lastFrame == 0 ? 1.0 / 60 : min(max(now - lastFrame, 0), 0.05)
        lastFrame = now
        // Smooths uneven frame timing.
        frameTime += (measured - frameTime) * 0.15
        let seconds = frameTime

        model.tick(seconds)
        if shownVisit != model.visit { startScene() }
        move(Float(seconds))
        updatePause()

        let camera = camera()
        updateLabels(camera)
        guard let pass = metalView.currentRenderPassDescriptor, let drawable = metalView.currentDrawable else { return }
        let look = look.value
        model.renderer.draw(
            YearInReviewFrame(
                from: shapes.from, to: shapes.to, progress: progress, interrupted: interrupted, time: time, camera: camera,
                pointer: smoothPointer ?? [9, 9], highlightedDay: highlightedDay, tint: [look[0], look[1], look[2]],
                exposure: look[3], daylight: min(max(look[5], 0), 1), trueColor: min(max(look[6], 0), 1)),
            into: pass, size: metalView.drawableSize, presenting: drawable)
        easeLoadIfNeeded()
    }

    private func startScene() {
        let isFirst = shownVisit == -1
        shownVisit = model.visit
        if isFirst || model.isCalm {
            shapes = (model.scene.shape, model.scene.shape)
            progress = 1
            look.jump(to: lookTarget)
        }
        spin = 0
        makeLabels()
    }

    private func move(_ seconds: Float) {
        let scene = model.scene
        let isCalm = model.isCalm
        if !isCalm { time += seconds }
        // Only one move can be interrupted, so a second skip waits.
        if shapes.to != scene.shape, interrupted == nil {
            interrupted = progress < 1 ? (shapes.from, progress) : nil
            shapes = (shapes.to, scene.shape)
            progress = 0
        }
        let hurry: Float = shapes.to == scene.shape ? 1 : 3
        progress = min(1, progress + seconds * hurry / (shapes.from == .seed ? 3.4 : 3))
        if progress == 1 { interrupted = nil }

        var viewTarget = scene.camera
        if bounds.width < bounds.height, scene.shape == .city { viewTarget.z += 2 }
        if isCalm {
            view.jump(to: viewTarget)
            look.jump(to: lookTarget)
        } else {
            view.move(to: viewTarget, seconds: seconds, stiffness: 2.6)
            look.move(to: lookTarget, seconds: seconds, stiffness: 2.6)
        }

        if let pointer {
            let from = smoothPointer ?? pointer
            smoothPointer = from + (pointer - from) * (1 - exp(-seconds * 9))
        } else {
            smoothPointer = nil
        }
        // The first screen ignores the pointer.
        let pull = isCalm || scene.shape == .seed ? .zero : (pointer.map { SIMD2($0.x, -$0.y) } ?? .zero)
        parallax.move(to: pull, seconds: seconds, stiffness: 3)
        if !isDragging {
            orbit.x = (orbit.x + spin) * exp(-seconds * 0.5)
            orbit.y *= exp(-seconds * 0.7)
            spin *= exp(-seconds * 3.7)
        }
    }

    private var lookTarget: SIMD8<Float> {
        let scene = model.scene
        return [
            scene.tint.x, scene.tint.y, scene.tint.z, scene.exposure(isDark: isDark), scene.lift, isDark ? 0 : 1, scene.shape == .app ? 1 : 0, 0,
        ]
    }

    private func camera() -> YearInReviewCamera {
        let aspect = Float(bounds.width / bounds.height), isNarrow = aspect < 1
        return YearInReviewCamera(
            yaw: view.value.x + orbit.x + parallax.value.x * 0.22 + 0.09 * sin(time * 0.17),
            pitch: view.value.y + orbit.y + parallax.value.y * 0.14 + 0.03 * sin(time * 0.23),
            distance: view.value.z,
            shift: [isNarrow ? 0 : view.value.w, isNarrow ? 0.26 : look.value[4]],
            aspect: aspect)
    }

    /// Lowers frame rate, then resolution, then light count.
    private func easeLoadIfNeeded() {
        framesSinceChange += 1
        // Low Power Mode can change midway.
        if framesSinceChange % 90 == 0 { updateFrameRate() }
        guard framesSinceChange > 90, model.renderer.averageGPUTime * Double(metalView.preferredFramesPerSecond) > 0.66 else { return }
        framesSinceChange = 0
        model.renderer.resetGPUTime()
        if metalView.preferredFramesPerSecond > 60 {
            maximumFrameRate = 60
            updateFrameRate()
        } else if resolution > 0.6 {
            resolution *= 0.8
            updateDrawableSize()
        } else {
            _ = model.renderer.reduceLights()
        }
    }

    // MARK: - Labels

    private func updateColors() {
        isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let theme = YearInReviewTheme(isDark: isDark)
        for label in labels {
            label.layer.foregroundColor = NSColor(label.isProminent ? theme.ink : theme.softInk).cgColor
            label.layer.shadowColor = NSColor(theme.paper).cgColor
        }
        dayLabel.text.foregroundColor = NSColor(theme.paper).cgColor
        dayLabel.backgroundColor = NSColor(theme.ink).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
        // Wake a resting picture so it redraws.
        lastActivity = CACurrentMediaTime()
        updatePause()
    }

    private func style(_ label: CATextLayer, size: CGFloat) {
        label.font = NSFont.systemFont(ofSize: size, weight: .semibold)
        label.fontSize = size
        label.alignmentMode = .center
        label.contentsScale = window?.backingScaleFactor ?? 2
        label.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        label.zPosition = 1
    }

    private func setText(_ text: String, of label: CATextLayer, size: CGFloat) {
        let measured = NSAttributedString(
            string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)]
        ).size()
        label.string = text
        label.bounds.size = CGSize(width: ceil(measured.width) + 4, height: ceil(measured.height))
    }

    private func makeLabels() {
        let old = labels.map(\.layer)
        CATransaction.begin()
        CATransaction.setCompletionBlock { old.forEach { $0.removeFromSuperlayer() } }
        old.forEach { $0.opacity = 0 }
        CATransaction.commit()
        labels = model.scene.labels.map { label in
            let layer = CATextLayer()
            let size: CGFloat = label.isProminent ? 15 : 13
            style(layer, size: size)
            setText(label.text, of: layer, size: size)
            layer.shadowOpacity = 0.9
            layer.shadowRadius = 5
            layer.shadowOffset = .zero
            layer.opacity = 0
            self.layer?.addSublayer(layer)
            return (layer, label.position, label.isProminent)
        }
        if dayLabel.superlayer == nil { layer?.addSublayer(dayLabel) }
        updateColors()
        dayLabel.opacity = 0
        highlightedDay = -1
    }

    private func updateLabels(_ camera: YearInReviewCamera) {
        let isCity = model.scene.shape == .city
        for label in labels {
            var point = camera.project(label.position, in: bounds.size)
            let half = label.layer.bounds.width / 2 + 12
            point.x = min(max(point.x, half), bounds.width - half)
            label.layer.position = point
            let isHidden = progress < 0.8 || shapes.to != model.scene.shape || (isCity && label.isProminent && highlightedDay >= 0)
            let opacity: Float = isHidden ? 0 : 1
            if label.layer.opacity != opacity { label.layer.opacity = opacity }
        }
        if isCity { highlightDay(camera) }
    }

    private func highlightDay(_ camera: YearInReviewCamera) {
        let data = model.story.data
        var nearest = -1, distance: CGFloat = 14, front: Float = 0, place = CGPoint.zero
        if progress > 0.8, !isDragging, let pointer {
            let mouse = CGPoint(
                x: CGFloat(pointer.x + 1) / 2 * bounds.width, y: CGFloat(pointer.y + 1) / 2 * bounds.height)
            for day in data.dailyWords.indices {
                let base = city.base(ofDay: day), low = camera.project(base, in: bounds.size)
                let high = camera.project(city.roof(ofDay: day), in: bounds.size)
                let edge = camera.project(base + [city.cell * 0.38, 0, 0], in: bounds.size)
                let onWall = min(max(mouse.y, low.y), max(low.y, high.y))
                // A roof wins over a wall, and a wall in front wins over one behind.
                let wall = max(0, hypot(mouse.x - low.x, mouse.y - onWall) - abs(edge.x - low.x))
                let gap = min(hypot(mouse.x - high.x, mouse.y - high.y), wall + 6)
                if gap < distance || gap == distance && base.z > front {
                    (nearest, distance, front, place) = (day, gap, base.z, high)
                }
            }
        }
        if nearest >= 0 {
            if nearest != highlightedDay {
                let date = data.date(ofDay: nearest).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                let words = data.dailyWords[nearest]
                let text = words > 0
                    ? String(localized: "\(date), \(words.formatted()) words") : String(localized: "\(date), a day off")
                setText(text, of: dayLabel.text, size: 14)
                dayLabel.fitText()
            }
            let half = dayLabel.bounds.width / 2 + 12
            dayLabel.position = CGPoint(
                x: min(max(place.x, half), bounds.width - half), y: min(place.y + 24, bounds.height - 40))
        }
        let opacity: Float = nearest >= 0 ? 1 : 0
        if dayLabel.opacity != opacity { dayLabel.opacity = opacity }
        highlightedDay = nearest
    }

    // MARK: - Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    private func noteActivity(_ event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil)
        guard bounds.width > 0, bounds.height > 0 else { return }
        pointer = [Float(place.x / bounds.width) * 2 - 1, Float(place.y / bounds.height) * 2 - 1]
        lastActivity = CACurrentMediaTime()
        model.wake()
        updatePause()
    }

    override func mouseMoved(with event: NSEvent) { noteActivity(event) }
    override func mouseExited(with event: NSEvent) { pointer = nil }

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        noteActivity(event)
    }

    override func mouseDragged(with event: NSEvent) {
        noteActivity(event)
        spin = Float(event.deltaX) * 0.0045
        orbit.x += spin
        orbit.y = min(max(orbit.y + Float(event.deltaY) * 0.003, -0.7), 0.7)
    }

    override func mouseUp(with event: NSEvent) { isDragging = false }

    override func scrollWheel(with event: NSEvent) {
        let amount = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        let now = CACurrentMediaTime()
        // Mouse wheels report no phase, so use a delay.
        if event.phase == .began || event.phase.isEmpty && now - lastScroll > 0.6 { hasTurnedPage = false }
        guard event.momentumPhase.isEmpty, !hasTurnedPage, abs(amount) > (event.hasPreciseScrollingDeltas ? 4 : 0.5) else { return }
        hasTurnedPage = true
        lastScroll = now
        model.wake()
        amount < 0 ? model.advance() : model.goBack()
    }
}

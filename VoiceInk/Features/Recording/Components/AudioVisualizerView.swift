import AppKit
import QuartzCore
import SwiftUI

/// Live level bars, drawn as plain layers and moved by a display link, so a recording never re-runs SwiftUI per frame.
struct AudioVisualizer: NSViewRepresentable {
    let audioMeterProvider: () -> AudioMeter
    let color: Color
    let isActive: Bool

    fileprivate static let barCount = 15
    fileprivate static let barWidth: CGFloat = 3
    fileprivate static let barSpacing: CGFloat = 2
    fileprivate static let minHeight: CGFloat = 4
    fileprivate static let maxHeight: CGFloat = 28
    fileprivate static let phases: [Double] = (0..<barCount).map { Double($0) * 0.4 }
    fileprivate static let size = CGSize(
        width: CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing,
        height: maxHeight
    )

    func makeNSView(context: Context) -> BarsView {
        BarsView(frame: CGRect(origin: .zero, size: Self.size))
    }

    func updateNSView(_ view: BarsView, context: Context) {
        view.audioMeterProvider = audioMeterProvider
        view.barColor = color.opacity(0.85).resolve(in: context.environment).cgColor
        view.reduceMotion = context.environment.accessibilityReduceMotion
        view.isActive = isActive
    }

    static func dismantleNSView(_ view: BarsView, coordinator: ()) {
        view.stop()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? {
        Self.size
    }

    fileprivate static func barHeight(for index: Int, at time: TimeInterval, audioMeter: AudioMeter, isActive: Bool, reduceMotion: Bool) -> CGFloat {
        guard isActive else { return minHeight }

        let amplitude = max(0, min(1, pow(audioMeter.averagePower, 0.7)))  // boosted for visibility
        let wave = reduceMotion ? 0.75 : sin(time * 8 + phases[index]) * 0.5 + 0.5
        let centerDistance = abs(Double(index) - Double(barCount) / 2) / Double(barCount / 2)
        let centerBoost = 1.0 - (centerDistance * 0.4)

        return max(minHeight, minHeight + CGFloat(amplitude * wave * centerBoost) * (maxHeight - minHeight))
    }

    final class BarsView: NSView {
        var audioMeterProvider: (() -> AudioMeter)?
        var barColor: CGColor? {
            didSet { LayerMotion.withoutActions { bars.forEach { $0.backgroundColor = barColor } } }
        }
        var isActive = false {
            didSet { if isActive != oldValue { updateLink() } }
        }

        var reduceMotion = false {
            didSet { if reduceMotion != oldValue { link?.preferredFrameRateRange = frameRate } }
        }

        /// Reduce Motion follows the level without the wave, ten times a second.
        private var frameRate: CAFrameRateRange {
            reduceMotion ? CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10) : LayerMotion.smoothFrameRate
        }

        private var bars: [CALayer] = []
        private var link: CADisplayLink?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for _ in 0..<AudioVisualizer.barCount {
                let bar = CALayer()
                bar.cornerRadius = AudioVisualizer.barWidth / 2
                layer?.addSublayer(bar)
                bars.append(bar)
            }
            draw(at: Date().timeIntervalSince1970)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            LayerMotion.matchBackingScale(of: bars, in: self)
            updateLink()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            LayerMotion.matchBackingScale(of: bars, in: self)
        }

        override func layout() {
            super.layout()
            draw(at: Date().timeIntervalSince1970)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func stop() {
            link?.invalidate()
            link = nil
        }

        fileprivate func tick() {
            // A torn-down recorder panel never animates in the background.
            guard window != nil, isActive else {
                stop()
                return
            }
            draw(at: Date().timeIntervalSince1970)
        }

        private func updateLink() {
            guard isActive, window != nil else {
                stop()
                draw(at: Date().timeIntervalSince1970)
                return
            }
            guard link == nil else { return }
            let newLink = displayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
            newLink.preferredFrameRateRange = frameRate
            newLink.add(to: .main, forMode: .common)
            link = newLink
        }

        private func draw(at time: TimeInterval) {
            let meter = isActive ? (audioMeterProvider?() ?? AudioMeter(averagePower: 0, peakPower: 0)) : AudioMeter(averagePower: 0, peakPower: 0)
            let size = AudioVisualizer.size
            let originX = (bounds.width - size.width) / 2
            LayerMotion.withoutActions {
                for (index, bar) in bars.enumerated() {
                    let height = AudioVisualizer.barHeight(for: index, at: time, audioMeter: meter, isActive: isActive, reduceMotion: reduceMotion)
                    bar.frame = CGRect(
                        x: originX + CGFloat(index) * (AudioVisualizer.barWidth + AudioVisualizer.barSpacing),
                        y: (bounds.height - height) / 2,
                        width: AudioVisualizer.barWidth,
                        height: height
                    )
                }
            }
        }
    }
}

/// Holds the bars weakly: a display link retains its target, and a released panel must not keep one running.
@MainActor
private final class DisplayLinkProxy: NSObject {
    private weak var view: AudioVisualizer.BarsView?

    init(_ view: AudioVisualizer.BarsView) {
        self.view = view
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let view else {
            link.invalidate()
            return
        }
        view.tick()
    }
}

// Flat bars shown when the recorder is idle (no audio input)
struct StaticVisualizer: View {
    private let barCount = 15
    private let barWidth: CGFloat = 3
    private let barHeight: CGFloat = 4
    private let barSpacing: CGFloat = 2
    let color: Color

    var body: some View {
        HStack(spacing: barSpacing) {
            ForEach(0..<barCount, id: \.self) { _ in
                RoundedRectangle(cornerRadius: barWidth / 2)
                    .fill(color.opacity(0.5))
                    .frame(width: barWidth, height: barHeight)
            }
        }
    }
}

// MARK: - Processing Status Display

struct ProcessingStatusDisplay: View {
    enum Mode {
        case transcribing
        case enhancing
    }

    let mode: Mode
    let color: Color

    private var label: LocalizedStringKey {
        switch mode {
        case .transcribing: return "Transcribing"
        case .enhancing: return "Enhancing"
        }
    }

    private var animationSpeed: Double {
        switch mode {
        case .transcribing: return 0.18
        case .enhancing: return 0.22
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .foregroundColor(color)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.5)

            ProgressAnimation(color: color, animationSpeed: animationSpeed)
        }
        .frame(height: 28)  // matches AudioVisualizer maxHeight to prevent layout shift
    }
}

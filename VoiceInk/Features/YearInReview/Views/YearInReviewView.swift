import SwiftUI

struct YearInReviewView: View {
    let model: YearInReviewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                YearInReviewTheme(colorScheme).paper
                YearInReviewStage(model: model, visit: model.visit, isPlaying: model.isPlaying, isCovered: model.isSharing)

                YearInReviewCaption(model: model, size: geometry.size)
                    .id(model.visit)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.4))))
                    .accessibilityHidden(model.isSharing)

                YearInReviewControls(model: model)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 22)
                    .padding(.top, 24)
                    .opacity(model.isSharing ? 0 : model.showsControls ? 1 : 0.25)
                    .animation(.easeInOut(duration: 0.5), value: model.showsControls)
                    .disabled(model.isSharing)
                    .accessibilityHidden(model.isSharing)

                if model.isSharing {
                    YearInReviewShareView(model: model)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.4), value: model.visit)
            .animation(.easeInOut(duration: 0.35), value: model.isSharing)
        }
        .background(YearInReviewTheme(colorScheme).paper)
        .ignoresSafeArea()
        .onAppear { model.start() }
    }
}

// MARK: - Words

private struct YearInReviewCaption: View {
    let model: YearInReviewModel
    let size: CGSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var reveal = 0.0
    @State private var counted = 0.0

    var body: some View {
        let scene = model.scene
        let theme = YearInReviewTheme(colorScheme)
        let isNarrow = size.width < size.height
        let isLeading = scene.layout == .leading && !isNarrow

        VStack(alignment: isLeading ? .leading : .center, spacing: 18) {
            if let count = scene.count {
                VStack(spacing: 0) {
                    CountingNumber(value: Double(count) * counted)
                        .font(.system(size: min(max(size.width * 0.135, 64), 220), weight: .heavy, design: .rounded))
                        .tracking(-size.width * 0.005)
                        .minimumScaleFactor(0.5)
                        .accessibilityLabel(Text(count.formatted()))
                    title(scene.title, size: min(max(size.width * 0.05, 34), 78))
                }
            } else {
                title(scene.title, size: titleSize(for: scene.layout))
            }

            Text(scene.detail)
                .font(.system(size: min(max(size.width * 0.0155, 17), 23), weight: .medium))
                .foregroundStyle(theme.softInk)
                .lineSpacing(4)
                .frame(maxWidth: isLeading ? 520 : 720, alignment: isLeading ? .leading : .center)
                .opacity(reveal)
                .shadow(color: theme.paper.opacity(0.8), radius: 8)

            if model.isLast { actions }
        }
        .multilineTextAlignment(isLeading ? .leading : .center)
        .foregroundStyle(theme.ink)
        .frame(maxWidth: isLeading ? min(620, size.width * 0.44) : size.width - 48, alignment: isLeading ? .leading : .center)
        .padding(.leading, isLeading ? min(max(size.width * 0.06, 24), 110) : 0)
        .padding(.bottom, scene.layout == .center ? 0 : isLeading ? 0 : min(max(size.height * 0.12, 90), 140))
        .frame(
            maxWidth: .infinity, maxHeight: .infinity,
            alignment: isLeading ? .leading : scene.layout == .center ? .center : .bottom)
        .allowsHitTesting(model.isLast)
        .onAppear(perform: start)
    }

    private func titleSize(for layout: YearInReviewScene.Layout) -> CGFloat {
        layout == .leading
            ? min(max(size.width * 0.05, 34), 78) : min(max(size.width * 0.042, 32), 62)
    }

    private func title(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .tracking(-size * 0.035)
            .fixedSize(horizontal: false, vertical: true)
            .textRenderer(YearInReviewReveal(progress: reveal))
            .shadow(color: YearInReviewTheme(colorScheme).paper.opacity(0.6), radius: 14)
            .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button("Share My Year") { model.isSharing = true }
                .glassPrimaryButton(.extraLarge)
                .tint(AppTheme.Dashboard.blue)
            Button("Play Again") { model.replay() }
                .glassSecondaryButton(.extraLarge)
            Button("Done") { model.onClose() }
                .glassSecondaryButton(.extraLarge)
        }
        .padding(.top, 10)
        .opacity(reveal)
    }

    private func start() {
        guard !model.isCalm else {
            reveal = 1
            counted = 1
            return
        }
        withAnimation(.easeOut(duration: 1.3).delay(model.scene.count == nil ? 0.5 : 1.3)) { reveal = 1 }
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 2.6).delay(0.3)) { counted = 1 }
    }
}

private struct CountingNumber: View, Animatable {
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(Int(value.rounded()).formatted())
            .monospacedDigit()
            .lineLimit(1)
    }
}

private struct YearInReviewReveal: TextRenderer {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard progress < 1 else {
            for line in layout { context.draw(line) }
            return
        }
        let glyphs = layout.flatMap { $0 }.flatMap { $0 }
        let window = 0.45
        for (index, glyph) in glyphs.enumerated() {
            let start = Double(index) / Double(max(glyphs.count, 1)) * (1 - window)
            let shown = min(max((progress - start) / window, 0), 1)
            guard shown > 0 else { continue }
            var copy = context
            copy.opacity = shown
            copy.translateBy(x: 0, y: (1 - shown) * 14)
            if shown < 1 { copy.addFilter(.blur(radius: (1 - shown) * 10)) }
            copy.draw(glyph)
        }
    }
}

// MARK: - Controls

private struct YearInReviewControls: View {
    let model: YearInReviewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ink = YearInReviewTheme(colorScheme).ink

        VStack {
            HStack {
                Spacer()
                GlassIconButton(systemImage: "xmark", help: "Close", tint: ink, size: 40, action: { model.onClose() })
            }
            Spacer()
            HStack(spacing: 14) {
                GlassIconButton(
                    systemImage: model.isLast ? "arrow.counterclockwise" : model.isPlaying ? "pause.fill" : "play.fill",
                    help: model.isLast ? "Play Again" : model.isPlaying ? "Pause" : "Play",
                    tint: ink, size: 40, action: { model.togglePlaying() })

                HStack(spacing: 5) {
                    ForEach(model.scenes.indices, id: \.self) { index in
                        YearInReviewSegment(model: model, index: index)
                    }
                }

                GlassIconButton(
                    systemImage: model.isSoundOn ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    help: model.isSoundOn ? "Turn Sound Off" : "Turn Sound On",
                    tint: ink, size: 40, action: { model.isSoundOn.toggle() })
            }
        }
    }
}

private struct YearInReviewSegment: View {
    let model: YearInReviewModel
    let index: Int
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let ink = YearInReviewTheme(colorScheme).ink
        let isCounting = index == model.index && model.isPlaying && !model.isLast && !model.isSharing

        Button {
            model.wake()
            model.go(to: index)
        } label: {
            Capsule()
                .fill(ink.opacity(isHovered ? 0.4 : 0.2))
                .overlay {
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isCounting)) { _ in
                        Rectangle()
                            .fill(ink)
                            .scaleEffect(x: filled, anchor: .leading)
                            .animation(model.isCalm ? nil : .smooth(duration: 0.45), value: model.visit)
                    }
                }
                .clipShape(Capsule())
                .frame(height: isHovered ? 6 : 4)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .contentShape(Rectangle())
                .animation(.smooth(duration: 0.2), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(Text(model.scenes[index].title))
        .accessibilityAddTraits(index == model.index ? .isSelected : [])
    }

    private var filled: Double {
        if index != model.index { return index < model.index ? 1 : 0 }
        if model.isLast || model.isCalm { return 1 }
        return model.sceneProgress
    }
}

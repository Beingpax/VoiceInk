import SwiftUI

/// A ring of light that grows across the window from where the license was activated.
enum LicenseCelebration {
    static let coordinateSpace = "LicenseCelebration"

    /// Set by the Pro page's activate button; the bloom starts from the window centre when nothing reports it.
    @MainActor static var origin: (reporter: UUID, point: CGPoint)?
}

extension View {
    func licenseCelebrationPresenter() -> some View {
        modifier(LicenseCelebrationPresenter())
    }

    /// Reports this view's centre as the point the activation bloom grows from.
    func licenseCelebrationOrigin() -> some View {
        modifier(LicenseCelebrationOriginReporter())
    }
}

private struct LicenseCelebrationOriginReporter: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .named(LicenseCelebration.coordinateSpace))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { center in
                LicenseCelebration.origin = (id, center)
            }
            .onDisappear {
                // Another reporter may have taken over while this one was leaving.
                if LicenseCelebration.origin?.reporter == id {
                    LicenseCelebration.origin = nil
                }
            }
    }
}

private struct LicenseCelebrationPresenter: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bloom: Bloom?
    @State private var dismissal: Task<Void, Never>?

    private struct Bloom: Identifiable {
        let id = UUID()
        let origin: CGPoint?
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let bloom {
                    LicenseBloom(origin: bloom.origin)
                        .id(bloom.id)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(.named(LicenseCelebration.coordinateSpace))
            .onReceive(NotificationCenter.default.publisher(for: .licenseCelebrationRequested)) { _ in
                guard !reduceMotion else { return }
                show()
            }
            .onDisappear {
                dismissal?.cancel()
                bloom = nil
            }
    }

    private func show() {
        dismissal?.cancel()
        bloom = Bloom(origin: LicenseCelebration.origin?.point)
        dismissal = Task { @MainActor in
            try? await Task.sleep(for: LicenseBloom.lifetime)
            guard !Task.isCancelled else { return }
            bloom = nil
        }
    }
}

private struct LicenseBloom: View {
    static let lifetime: Duration = .seconds(1.3)

    let origin: CGPoint?

    @Environment(\.colorScheme) private var colorScheme
    @State private var growth: CGFloat = 0.01
    @State private var ringOpacity: Double = 1
    @State private var flash: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let offset = proxy.frame(in: .named(LicenseCelebration.coordinateSpace)).origin
            let center = origin.map { CGPoint(x: $0.x - offset.x, y: $0.y - offset.y) }
                ?? CGPoint(x: size.width / 2, y: size.height / 2)
            let reach = hypot(max(center.x, size.width - center.x), max(center.y, size.height - center.y)) * 1.08

            ZStack {
                BloomRing(center: center, reach: reach, growth: growth, isDark: colorScheme == .dark)
                    .opacity(ringOpacity)
                    .blendMode(colorScheme == .dark ? .plusLighter : .normal)

                Circle()
                    .fill(RadialGradient(colors: [.white, .white.opacity(0.6), .clear], center: .center, startRadius: 0, endRadius: 18))
                    .frame(width: 36, height: 36)
                    .scaleEffect(0.4 + flash * 8.6)
                    .opacity(1 - Double(flash))
                    .position(center)
            }
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.timingCurve(0.22, 0.7, 0.2, 1, duration: 1.05)) { growth = 1 }
            withAnimation(.easeOut(duration: 0.6)) { flash = 1 }
            withAnimation(.easeInOut(duration: 0.5).delay(0.6)) { ringOpacity = 0 }
        }
    }
}

/// Redrawn at the window's size each frame, rather than scaling a huge layer.
private struct BloomRing: View, Animatable {
    let center: CGPoint
    let reach: CGFloat
    var growth: CGFloat
    let isDark: Bool

    var animatableData: CGFloat {
        get { growth }
        set { growth = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            Rectangle().fill(
                RadialGradient(
                    stops: isDark ? Self.darkStops : Self.lightStops,
                    center: UnitPoint(x: center.x / max(proxy.size.width, 1), y: center.y / max(proxy.size.height, 1)),
                    startRadius: 0,
                    endRadius: max(reach * growth, 1)
                )
            )
        }
    }

    private static let lightStops: [Gradient.Stop] = [
        .init(color: .white.opacity(0.07), location: 0),
        .init(color: .white.opacity(0.07), location: 0.72),
        .init(color: .white.opacity(0.95), location: 0.86),
        .init(color: .white.opacity(0.35), location: 0.92),
        .init(color: Color(white: 0.43).opacity(0.1), location: 0.96),
        .init(color: .clear, location: 1),
    ]

    private static let darkStops: [Gradient.Stop] = [
        .init(color: .white.opacity(0.05), location: 0),
        .init(color: .white.opacity(0.05), location: 0.72),
        .init(color: .white.opacity(0.42), location: 0.87),
        .init(color: .white.opacity(0.12), location: 0.93),
        .init(color: .clear, location: 1),
    ]
}

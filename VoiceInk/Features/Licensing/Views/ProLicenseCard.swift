import AppKit
import SwiftUI

// MARK: - Metrics

extension EnvironmentValues {
    /// Shrinks the card and everything on it in narrow windows.
    @Entry var proCardScale: CGFloat = 1
}

enum ProCardMetrics {
    static let size = CGSize(width: 420, height: 262)
    static let minimumScale: CGFloat = 0.66

    static func scaledSize(_ scale: CGFloat) -> CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }

    static func shape(_ scale: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
    }

    static func padding(_ scale: CGFloat) -> EdgeInsets {
        EdgeInsets(top: 22 * scale, leading: 24 * scale, bottom: 20 * scale, trailing: 24 * scale)
    }
}

// MARK: - Licensed card

struct ProTitaniumCard: View {
    let maskedKey: String
    let devices: String
    let version: String
    let didCopyKey: Bool
    /// Bumped once a reveal finishes, so the seal settles with a bounce.
    let sealBounce: Int
    /// Off while the cursor is still resting where it was when the card appeared.
    let isTiltEnabled: Bool
    /// How far the card has bloomed in from the activate button; 1 when fully shown.
    let revealGrowth: CGFloat
    let onCopyKey: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.proCardScale) private var scale
    @State private var pointer: CGPoint?

    private var size: CGSize {
        ProCardMetrics.scaledSize(scale)
    }

    private var tilt: CGSize {
        guard let pointer, !reduceMotion else { return .zero }
        return CGSize(
            width: (pointer.x / size.width - 0.5) * 14,
            height: (pointer.y / size.height - 0.5) * -14
        )
    }

    var body: some View {
        let shape = ProCardMetrics.shape(scale)

        content
            .padding(ProCardMetrics.padding(scale))
            .frame(width: size.width, height: size.height)
            .background {
                ZStack {
                    ProLicenseStyle.Metal.fill
                    BrushedTexture()
                }
            }
            .overlay { ProCardSheen(color: ProLicenseStyle.Metal.sheen) }
            .overlay { glare }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: ProLicenseStyle.Metal.bevel, startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            }
            // Masked before the tilt, so a tilted card is never cut off.
            .mask {
                ProCardRevealShape(growth: revealGrowth)
                    .blur(radius: revealGrowth < 1 ? 4 : 0)
            }
            .rotation3DEffect(.degrees(tilt.width), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(tilt.height), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .animation(.smooth(duration: 0.35), value: pointer)
            .onContinuousHover { phase in
                guard !reduceMotion, isTiltEnabled else {
                    pointer = nil
                    return
                }
                switch phase {
                case .active(let location): pointer = location
                case .ended: pointer = nil
                }
            }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ProCardBrand()
                Spacer()
                ProCardTag(isActive: true)
            }

            ProCardChip(isActive: true)
                .padding(.top, 16 * scale)

            Spacer(minLength: 0)

            Button(action: onCopyKey) {
                Text(didCopyKey ? String(localized: "Copied") : maskedKey)
                    .textCase(.uppercase)
                    .font(.system(size: 21 * scale, weight: .medium, design: .monospaced))
                    .tracking(2 * scale)
                    .lineLimit(1)
                    .foregroundStyle(ProLicenseStyle.Metal.engraved)
                    .shadow(color: ProLicenseStyle.Metal.engraveHighlight, radius: 0, y: 1)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy License Key")

            HStack(alignment: .bottom, spacing: 24 * scale) {
                ProCardField(label: "Valid", value: String(localized: "For life"))
                ProCardField(label: "Devices", value: devices)
                ProCardField(label: "Version", value: version)

                Spacer(minLength: 0)

                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 34 * scale, weight: .regular))
                    .symbolEffect(.bounce, options: .nonRepeating, value: sealBounce)
                    .foregroundStyle(ProLicenseStyle.Metal.ink)
                    .shadow(color: ProLicenseStyle.Metal.engraveHighlight, radius: 0, y: 1)
                    .accessibilityHidden(true)
            }
            .padding(.top, 14 * scale)
        }
        .foregroundStyle(ProLicenseStyle.Metal.ink)
    }

    @ViewBuilder
    private var glare: some View {
        if let pointer, !reduceMotion {
            RadialGradient(
                colors: [ProLicenseStyle.Metal.glare, .clear],
                center: UnitPoint(x: pointer.x / size.width, y: pointer.y / size.height),
                startRadius: 0,
                endRadius: 190 * scale
            )
            .blendMode(.softLight)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Trial card

struct ProBlankCard: View {
    @Binding var licenseKey: String
    var isKeyFocused: FocusState<Bool>.Binding
    let isHighlighted: Bool
    let statusLabel: LocalizedStringKey
    let statusValue: String
    let trialDaysRemaining: Int?
    let isValidating: Bool
    let onActivate: () -> Void

    @Environment(\.proCardScale) private var scale

    private var hasKey: Bool {
        !licenseKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isEdgeLit: Bool {
        isHighlighted || isKeyFocused.wrappedValue
    }

    /// Real keys are longer than the card; the start then slides off to the left behind a fade.
    private var isKeyOverflowing: Bool {
        // Monospaced glyphs advance about 0.6 of the point size, plus tracking.
        let keyWidth = CGFloat(licenseKey.count) * (21 * 0.6 + 2) * scale
        return keyWidth > (ProCardMetrics.size.width - 48 - Self.keyTrailingInset) * scale
    }

    private static let keyTrailingInset: CGFloat = 16

    /// Fades whichever end is cut off: the start while typing (the field scrolls to the end), the end otherwise.
    private var keyEdgeFades: some View {
        let isEditing = isKeyFocused.wrappedValue
        return HStack(spacing: 0) {
            keyEdgeFade(fromLeading: true)
                .opacity(isKeyOverflowing && isEditing ? 1 : 0)
            Spacer(minLength: 0)
            keyEdgeFade(fromLeading: false)
                .opacity(isKeyOverflowing && !isEditing ? 1 : 0)
        }
        .allowsHitTesting(false)
    }

    private func keyEdgeFade(fromLeading: Bool) -> some View {
        LinearGradient(
            colors: [ProLicenseStyle.blankEdge, ProLicenseStyle.blankEdge.opacity(0)],
            startPoint: fromLeading ? .leading : .trailing,
            endPoint: fromLeading ? .trailing : .leading
        )
        .frame(width: 28 * scale)
    }

    var body: some View {
        let shape = ProCardMetrics.shape(scale)
        let size = ProCardMetrics.scaledSize(scale)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ProCardBrand()
                Spacer()
                ProCardTag(isActive: false)
            }

            ProCardChip(isActive: false)
                .padding(.top, 16 * scale)

            Spacer(minLength: 0)

            TextField("", text: $licenseKey, prompt: Text(verbatim: "XXXX-XXXX-XXXX-XXXX").foregroundStyle(AppTheme.Text.muted))
                .textFieldStyle(.plain)
                .font(.system(size: 21 * scale, weight: .medium, design: .monospaced))
                .tracking(2 * scale)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // An overlay rather than a mask, since the field is an AppKit view underneath.
                .overlay { keyEdgeFades }
                .padding(.trailing, Self.keyTrailingInset * scale)
                .textCase(.uppercase)
                .autocorrectionDisabled()
                .focused(isKeyFocused)
                .onSubmit(onActivate)
                .accessibilityLabel("License key")

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    ProCardField(label: statusLabel, value: statusValue)

                    if let trialDaysRemaining {
                        HStack(spacing: 4 * scale) {
                            ForEach(0..<7, id: \.self) { day in
                                Capsule()
                                    .fill(day < trialDaysRemaining ? ProLicenseStyle.trialSegment : AppTheme.Surface.card)
                                    .frame(width: 18 * scale, height: 5 * scale)
                            }
                        }
                        .padding(.top, 8 * scale)
                        .accessibilityHidden(true)
                    }
                }

                Spacer(minLength: 0)

                activateButton
            }
            .padding(.top, 14 * scale)
        }
        .foregroundStyle(AppTheme.Text.primary)
        .padding(ProCardMetrics.padding(scale))
        .frame(width: size.width, height: size.height)
        .background(shape.fill(ProLicenseStyle.blankFill))
        .clipShape(shape)
        .overlay { ProCardEdge(isLit: isEdgeLit) }
        .contentShape(shape)
        .onTapGesture { isKeyFocused.wrappedValue = true }
        .animation(.smooth(duration: 0.25), value: isEdgeLit)
    }

    private var activateButton: some View {
        Button(action: onActivate) {
            ZStack {
                Circle()
                    .fill(hasKey ? AnyShapeStyle(ProLicenseStyle.buttonFill) : AnyShapeStyle(AppTheme.Surface.card))
                    .shadow(color: hasKey ? ProLicenseStyle.buttonShadow : .clear, radius: 8, y: 6)

                if isValidating {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 16 * scale, weight: .semibold))
                        .foregroundStyle(hasKey ? ProLicenseStyle.buttonText : AppTheme.Text.muted)
                }
            }
            .frame(width: 44 * scale, height: 44 * scale)
            .scaleEffect(hasKey ? 1.06 : 1)
            .animation(.smooth(duration: 0.25), value: hasKey)
        }
        .buttonStyle(.plain)
        .disabled(isValidating)
        .help("Activate")
        .accessibilityLabel("Activate")
        .licenseCelebrationOrigin()
    }
}

private struct ProCardEdge: View {
    let isLit: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.proCardScale) private var scale

    var body: some View {
        let shape = ProCardMetrics.shape(scale)

        if isLit && !reduceMotion && controlActiveState != .inactive {
            Color.clear.keyframeAnimator(initialValue: 0.0, repeating: true) { _, angle in
                shape.strokeBorder(
                    AngularGradient(colors: ProLicenseStyle.focusEdge, center: .center, angle: .degrees(angle)),
                    lineWidth: 1.5
                )
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(360.0, duration: 3.5)
                }
            }
        } else {
            shape.strokeBorder(isLit ? ProLicenseStyle.accent : AppTheme.GroupedCard.border, lineWidth: 1.5)
        }
    }
}

// MARK: - Card parts

private struct ProCardBrand: View {
    @Environment(\.proCardScale) private var scale

    var body: some View {
        HStack(spacing: 6 * scale) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 26 * scale, height: 26 * scale)
                .shadow(color: AppTheme.Shadow.soft, radius: 1.5, y: 1)
                .accessibilityHidden(true)

            Text(verbatim: "VoiceInk")
                .font(.system(size: 15 * scale, weight: .bold))
        }
    }
}

private struct ProCardTag: View {
    let isActive: Bool

    @Environment(\.proCardScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9 * scale, style: .continuous)

        Text(verbatim: "PRO")
            .font(.system(size: 12.5 * scale, weight: .black, design: .rounded))
            .tracking(1.6 * scale)
            .foregroundStyle(isActive ? ProLicenseStyle.Metal.tagText : AppTheme.Text.muted)
            .padding(.horizontal, 11 * scale)
            .padding(.vertical, 5 * scale)
            .background(shape.fill(isActive ? ProLicenseStyle.Metal.tagFill : .clear))
            .overlay {
                if !isActive {
                    shape.strokeBorder(AppTheme.Surface.controlActive, lineWidth: 1.5)
                }
            }
    }
}

private struct ProCardChip: View {
    let isActive: Bool

    @Environment(\.proCardScale) private var scale

    var body: some View {
        RoundedRectangle(cornerRadius: 8 * scale, style: .continuous)
            .fill(isActive ? AnyShapeStyle(ProLicenseStyle.Metal.chip) : AnyShapeStyle(AppTheme.Surface.subtle))
            .frame(width: 42 * scale, height: 31 * scale)
            .overlay {
                VStack(spacing: 7.5 * scale) {
                    Rectangle().frame(height: 1.5)
                    Rectangle().frame(height: 1.5)
                }
                .padding(.horizontal, 7 * scale)
                .foregroundStyle(isActive ? ProLicenseStyle.Metal.chipLine : AppTheme.Text.primary.opacity(0.1))
            }
            .accessibilityHidden(true)
    }
}

private struct ProCardField: View {
    let label: LocalizedStringKey
    let value: String

    @Environment(\.proCardScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * scale) {
            Text(label)
                .textCase(.uppercase)
                .font(.system(size: 9.5 * scale, weight: .bold))
                .tracking(1.3 * scale)
                .opacity(0.55)

            Text(value)
                .font(.system(size: 13 * scale, weight: .bold))
                .tracking(0.3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// A circle growing from the activate button; at full growth it covers the whole card.
private struct ProCardRevealShape: Shape {
    var growth: CGFloat

    var animatableData: CGFloat {
        get { growth }
        set { growth = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let origin = CGPoint(x: rect.width * 0.89, y: rect.height * 0.84)
        let radius = hypot(origin.x, origin.y) * 1.05 * growth
        return Path(ellipseIn: CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2))
    }
}

/// The card's resting shadow, drawn once under whichever card is showing.
struct ProCardFloor: View {
    @Environment(\.proCardScale) private var scale

    var body: some View {
        Ellipse()
            .fill(ProLicenseStyle.floor)
            .frame(width: ProCardMetrics.size.width * 0.72 * scale, height: 36 * scale)
            .blur(radius: 18 * scale)
            .offset(y: 22 * scale)
            .allowsHitTesting(false)
    }
}

private struct BrushedTexture: View {
    private static let tile: Image = {
        let image = NSImage(size: NSSize(width: 3, height: 1), flipped: false) { rect in
            ProLicenseStyle.Metal.grain.setFill()
            NSRect(x: 0, y: 0, width: 1, height: rect.height).fill()
            return true
        }
        return Image(nsImage: image)
    }()

    var body: some View {
        Rectangle()
            .fill(ImagePaint(image: Self.tile))
            .allowsHitTesting(false)
    }
}

/// One sweep every few seconds as a single animation, paused while the window is inactive.
private struct ProCardSheen: View {
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var phase: CGFloat = -1

    private enum Timing {
        static let firstPause: Duration = .seconds(0.9)
        static let pause: Duration = .seconds(4.2)
        static let sweep: TimeInterval = 2.8
    }

    private var isRunning: Bool {
        !reduceMotion && controlActiveState != .inactive
    }

    var body: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [.clear, color, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: proxy.size.width * 0.35, height: proxy.size.height * 2)
                .rotationEffect(.degrees(20))
                .offset(x: phase * proxy.size.width * 1.1)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .opacity(isRunning ? 1 : 0)
        .allowsHitTesting(false)
        .task(id: isRunning) {
            guard isRunning else { return }
            var pause = Timing.firstPause
            while !Task.isCancelled {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: Timing.sweep)) { phase = 1 }
                try? await Task.sleep(for: .seconds(Timing.sweep))
                phase = -1
                pause = Timing.pause
            }
        }
    }
}

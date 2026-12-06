import SwiftUI

/// A capsule volume slider with the knob inside the track and a speaker in the filled end.
struct VolumeSlider: View {
    @Binding var volume: Double
    let onEditingChanged: (Bool) -> Void

    init(volume: Binding<Double>, onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        _volume = volume
        self.onEditingChanged = onEditingChanged
    }

    @Environment(\.isEnabled) private var isEnabled
    @State private var isDragging = false

    private static let step = 0.05
    private static let knobFill = AppTheme.adaptive(light: .white, dark: NSColor(white: 0.94, alpha: 1))
    private static let trackFill = AppTheme.adaptive(
        light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.10))

    private let height: CGFloat = 24
    private let inset: CGFloat = 2
    private let iconWidth: CGFloat = 24
    private var knobSize: CGFloat { height - inset * 2 }

    static func speakerImage(for volume: Double) -> Image {
        volume > 0
            ? Image(systemName: "speaker.wave.3.fill", variableValue: volume)
            : Image(systemName: "speaker.slash.fill")
    }

    var body: some View {
        GeometryReader { proxy in
            let travel = max(proxy.size.width - iconWidth - knobSize - inset * 2, 1)
            let knobOffset = inset + iconWidth + travel * min(max(volume, 0), 1)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Self.trackFill)
                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.Accent.primary.opacity(0.78), AppTheme.Accent.primary],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: knobOffset + knobSize + inset)

                Self.speakerImage(for: volume)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.onAccent)
                    .frame(width: iconWidth)
                    .offset(x: inset)

                Circle()
                    .fill(Self.knobFill)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: AppTheme.Shadow.soft, radius: isDragging ? 3 : 1.5, y: isDragging ? 1 : 0.5)
                    .frame(width: knobSize, height: knobSize)
                    .scaleEffect(isDragging ? 0.9 : 1)
                    .offset(x: knobOffset)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        setVolume(atX: drag.location.x, travel: travel)
                    }
                    .onEnded { drag in
                        setVolume(atX: drag.location.x, travel: travel)
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: height)
        .saturation(isEnabled ? 1 : 0)
        .opacity(isEnabled ? 1 : 0.5)
        .allowsHitTesting(isEnabled)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isDragging)
        .accessibilityRepresentation {
            Slider(value: $volume, in: 0...1, step: Self.step, onEditingChanged: onEditingChanged)
        }
    }

    private func setVolume(atX x: CGFloat, travel: CGFloat) {
        let position = min(max(Double((x - inset - iconWidth - knobSize / 2) / travel), 0), 1)
        let newVolume = min((position / Self.step).rounded() * Self.step, 1)
        if newVolume != volume {
            volume = newVolume
        }
    }
}

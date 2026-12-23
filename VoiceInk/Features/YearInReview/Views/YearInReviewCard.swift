import SwiftUI

enum YearInReviewCardFormat: String, CaseIterable, Identifiable {
    case portrait, story

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .portrait: return "Portrait"
        case .story: return "Story"
        }
    }

    var size: CGSize {
        switch self {
        case .portrait: return CGSize(width: 1_080, height: 1_350)
        case .story: return CGSize(width: 1_080, height: 1_920)
        }
    }

    var aspect: CGFloat { size.width / size.height }
}

struct YearInReviewCard: View {
    let card: YearInReviewShareCard
    let year: Int
    let format: YearInReviewCardFormat
    let art: CGImage?
    let width: CGFloat
    let isDark: Bool

    private var theme: YearInReviewTheme { YearInReviewTheme(isDark: isDark) }

    var body: some View {
        // Sized from the width, so preview and export match.
        let unit = width / 1_080

        ZStack(alignment: .bottomLeading) {
            theme.paper
            if let art {
                Image(decorative: art, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .transition(.opacity)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(card.headline)
                    .font(.system(size: 92 * unit, weight: .heavy, design: .rounded))
                    .tracking(-3.2 * unit)
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Grid(alignment: .leading, horizontalSpacing: 40 * unit, verticalSpacing: 52 * unit) {
                    GridRow {
                        fact(0, unit: unit)
                        fact(1, unit: unit)
                    }
                    GridRow {
                        fact(2, unit: unit)
                        fact(3, unit: unit)
                    }
                }
                .padding(.top, 60 * unit)

                HStack(spacing: 16 * unit) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 54 * unit, height: 54 * unit)
                    Text("My \(String(year)) with VoiceInk")
                }
                .font(.system(size: 34 * unit, weight: .semibold))
                .foregroundStyle(theme.ink.opacity(0.85))
                .padding(.top, 76 * unit)
            }
            .padding(.horizontal, 80 * unit)
            .padding(.bottom, (format == .story ? 220 : 76) * unit)
        }
        .frame(width: width, height: width / format.aspect)
        .clipped()
        .environment(\.colorScheme, isDark ? .dark : .light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: ([card.headline] + card.facts.map { "\($0.value) \($0.caption)" }).joined(separator: ", ")))
    }

    private func fact(_ index: Int, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2 * unit) {
            Text(card.facts[index].value)
                .font(.system(size: 78 * unit, weight: .heavy, design: .rounded))
                .tracking(-3 * unit)
                .foregroundStyle(theme.digits[index])
            Text(card.facts[index].caption)
                .font(.system(size: 36 * unit, weight: .medium))
                .foregroundStyle(theme.softInk)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The same scene as the voice type page.
    static func frame(format: YearInReviewCardFormat, story: YearInReviewStory, isDark: Bool) -> YearInReviewFrame {
        let scene = story.voiceTypeScene
        let (lift, distance): (Float, Float) = format == .story ? (0.34, 3.5) : (0.4, 4.4)
        return YearInReviewFrame(
            from: scene.shape, to: scene.shape, time: 7,
            camera: YearInReviewCamera(
                yaw: 0, pitch: scene.camera.y, distance: distance, shift: [0, lift], aspect: Float(format.aspect)),
            tint: scene.tint, exposure: scene.exposure(isDark: isDark), daylight: isDark ? 0 : 1)
    }
}

import SwiftUI

enum AppTheme {
    enum Accent {
        static let primary = Color.accentColor
        static let fill = primary.opacity(0.12)
        static let border = primary.opacity(0.40)
        static let foreground = primary.opacity(0.65)
    }

    enum Surface {
        static let subtle = Color.primary.opacity(0.06)
        static let card = Color.primary.opacity(0.10)
        static let controlActive = Color.primary.opacity(0.14)
        static let materialCard = Color(nsColor: .controlBackgroundColor).opacity(0.50)
        static let control = Color(nsColor: .controlBackgroundColor)
        static let window = Color(nsColor: .windowBackgroundColor)
        static let textBackground = Color(nsColor: .textBackgroundColor)
        static let scrim = Color.black.opacity(0.12)
        static let logoTile = Color.white.opacity(0.92)
    }

    enum GroupedCard {
        static var fill: Color {
            // Solid when Reduce Transparency is on, as Apple asks of see-through surfaces.
            if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                return AppTheme.adaptive(light: .white, dark: liftedDark)
            }
            return AppTheme.adaptive(light: NSColor(white: 1, alpha: 0.8), dark: liftedDark.withAlphaComponent(0.6))
        }

        static var border: Color {
            if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
                return Border.control
            }
            return AppTheme.adaptive(light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.09))
        }

        static let shadow = AppTheme.adaptive(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 0, alpha: 0))

        private static let liftedDark = NSColor(srgbRed: 58 / 255, green: 58 / 255, blue: 60 / 255, alpha: 1)
    }

    enum Backdrop {
        static let tint = Surface.window.opacity(0.5)
        static let darkTint = Color(nsColor: NSColor(white: 0.08, alpha: 0.58))
        // Dark-mode shade over the sidebar and side panel.
        static let chrome = AppTheme.adaptive(light: .clear, dark: NSColor(white: 0, alpha: 0.2))
    }

    enum Shadow {
        static let subtle = Color.black.opacity(0.05)
        static let soft = Color.black.opacity(0.15)
        static let lifted = Color.black.opacity(0.22)
    }

    enum OnDark {
        static let text = Color.white
        static let textSecondary = Color.white.opacity(0.85)
        static let textTertiary = Color.white.opacity(0.66)
        static let textDisabled = Color.white.opacity(0.35)
        static let fillSubtle = Color.white.opacity(0.09)
        static let fill = Color.white.opacity(0.14)
        static let fillStrong = Color.white.opacity(0.2)
    }

    enum HUD {
        static let background = Color.black
        static let translucentBackground = Color.black.opacity(0.92)
        static let gradientBottom = Color(white: 0.15).opacity(0.9)
        static let inactiveSurface = Color(red: 0.30, green: 0.30, blue: 0.32)
        static let inactiveBorder = Color(red: 0.42, green: 0.42, blue: 0.44)
        static let inactiveMark = Color(red: 0.78, green: 0.78, blue: 0.80)
    }

    enum Glass {
        static let highlightTop = Color.white.opacity(0.72)
        static let highlightBottom = Color.white.opacity(0.54)
    }

    enum Keycap {
        static let face = AppTheme.adaptive(light: .white, dark: NSColor(white: 0.2, alpha: 1))
        static let shadow = AppTheme.adaptive(light: .systemGray, dark: .black)
        static let innerHighlight = AppTheme.adaptive(
            light: NSColor(white: 1, alpha: 0.3), dark: NSColor(white: 1, alpha: 0.1))
    }

    enum History {
        static let neutralRest = AppTheme.adaptive(light: NSColor(white: 0.865, alpha: 1), dark: NSColor(white: 0.30, alpha: 1))
        static let neutralHover = AppTheme.adaptive(light: NSColor(white: 0.825, alpha: 1), dark: NSColor(white: 0.34, alpha: 1))
        static let neutralPressed = AppTheme.adaptive(light: NSColor(white: 0.78, alpha: 1), dark: NSColor(white: 0.385, alpha: 1))
    }

    static func familyColor(hue: Double) -> Color {
        Color(hue: hue / 360, saturation: 0.6, brightness: 0.82)
    }

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    enum Border {
        static let subtle = Color(nsColor: .separatorColor).opacity(0.3)
        static let control = Color(nsColor: .separatorColor)
    }

    enum Selection {
        static let unemphasized = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    }

    enum Status {
        static let positive = Color(nsColor: .systemGreen)
        static let infoStrong = Color(nsColor: .systemBlue)
        static let warningStrong = Color(nsColor: .systemOrange)
        static let error = Color(nsColor: .systemRed)
        static let neutral = Color(nsColor: .systemGray)
    }

    enum Data {
        static let transcript = Color.indigo
        static let audio = Color.teal
        static let enhancement = Color.mint
        static let purple = Color(nsColor: .systemPurple)
    }

    enum Dashboard {
        static let blue = dynamic(light: 0x3043FF, dark: 0x4252FF)
        static let blueSoft = dynamic(light: 0x6A78FF, dark: 0x7280FF)
        static let blueDeep = dynamic(light: 0x2536E8, dark: 0x2635D6)
        static let violet = rgb(0x7B4DFF)
        static let highlight = rgb(0xB3B9FF)
        static let highlightDeep = rgb(0x9AA2FF)
        static let highlightEdge = rgb(0x6E78F0)
        static let flame = [Color.yellow, Status.warningStrong, Status.error]
        static let ink = rgb(0x0F1024)
        /// Extra hues for charts with many series, such as one per AI model.
        static let sky = dynamic(light: 0x1FA8E0, dark: 0x4CC9F0)
        static let mint = dynamic(light: 0x22B07D, dark: 0x3DD6A5)
        static let amber = dynamic(light: 0xF5A300, dark: 0xFFC53D)
        static let coral = dynamic(light: 0xF2663F, dark: 0xFF8A65)
        static let pink = dynamic(light: 0xE8458B, dark: 0xF472B6)
        static let slate = dynamic(light: 0x8B8FA8, dark: 0x6E7290)
        /// Opaque so stacked sheets hide the ones beneath.
        static let paper = dynamic(light: 0xFFFFFF, dark: NSColor(white: 0.30, alpha: 1))
        static let paperLine = dynamic(light: 0xECEEFF, dark: NSColor(white: 0.44, alpha: 1))
        /// Ghost bars, ring grooves and empty days.
        static let groove = dynamic(light: 0xECEEFF, dark: NSColor(white: 1, alpha: 0.10))
        static let accentText = dynamic(light: 0x3043FF, dark: 0x9AA4FF)
        static let timeTokenFill = dynamic(light: 0x0F1024, dark: 0xFFFFFF)
        static let timeTokenText = dynamic(light: 0xFFFFFF, dark: 0x0F1024)
        static let timeTokenIcon = dynamic(light: 0xB3B9FF, dark: 0x3043FF)

        private static func rgb(_ hex: Int) -> Color {
            Color(nsColor: nsColor(hex))
        }

        private static func dynamic(light: Int, dark: Int) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? nsColor(dark) : nsColor(light)
            })
        }

        private static func dynamic(light: Int, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : nsColor(light)
            })
        }

        private static func nsColor(_ hex: Int) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }

    enum Sidebar {
        static let dashboard = Status.warningStrong
        static let modes = Color(nsColor: .systemIndigo)
        static let models = Color(nsColor: .systemBrown)
        static let history = Color(nsColor: .systemPink)
        static let dictionary = Status.infoStrong
        static let transcribeAudio = Color(red: 0.86, green: 0.32, blue: 0.27)
        static let fallback = Status.neutral
        static let license = Status.positive
    }

    enum Waveform {
        static let hover = Color.primary.opacity(0.7)
        static let playedLower = Color.primary
        static let playedUpper = Color.primary.opacity(0.80)
        static let unplayedLower = Color.primary.opacity(0.30)
        static let unplayedUpper = Color.primary.opacity(0.20)
    }

    enum Text {
        static let primary = Color(nsColor: .labelColor)
        static let secondary = Color(nsColor: .secondaryLabelColor)
        static let muted = secondary.opacity(0.70)
        static let disabled = Color(nsColor: .disabledControlTextColor)
        static let onAccent = Color(nsColor: .alternateSelectedControlTextColor)
    }

    enum NativeText {
        static let primary = NSColor.labelColor
    }

    enum Radius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 10
        static let large: CGFloat = 14
        static let xlarge: CGFloat = 20
    }
}

/// Sizes above Apple's text styles, only for big numbers and headlines on the Dashboard, Pro page and onboarding.
enum DisplayFontSize {
    static let small: CGFloat = 30
    static let medium: CGFloat = 40
    static let large: CGFloat = 52
}

enum ProLicenseStyle {
    static let accent = dynamic(light: 0x636366, dark: 0xC7C7CC)
    static let trialSegment = dynamic(light: 0x8E8E93, dark: 0xC7C7CC)
    static let buttonText = dynamic(light: 0xFFFFFF, dark: 0x1B1B1E)
    static let buttonFill = LinearGradient(
        colors: [dynamic(light: 0x636366, dark: 0xF2F2F4), dynamic(light: 0x2C2C2E, dark: 0xC7C7CC)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let buttonShadow = AppTheme.Shadow.lifted

    /// The blank card's colour where the key field meets its left edge.
    static let blankEdge = dynamic(light: 0xF8F8FB, dark: 0x28282D)
    static let blankFill = LinearGradient(
        colors: [dynamic(light: 0xFCFCFE, dark: 0x2A2A2F), dynamic(light: 0xF1F2F7, dark: 0x222226)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let focusEdge = [
        rgb(0xC7C7CC),
        dynamic(light: 0x636366, dark: 0x8E8E93),
        dynamic(light: 0xF2F2F7, dark: 0x48484A),
        rgb(0xC7C7CC),
    ]
    static let floor = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0, alpha: 0.7)
            : NSColor(srgbRed: 60 / 255, green: 60 / 255, blue: 67 / 255, alpha: 0.3)
    })

    /// Fixed colours, so the card looks the same in light and dark mode.
    enum Metal {
        static let fill = LinearGradient(
            stops: [
                .init(color: rgb(0xF8F8FA), location: 0),
                .init(color: rgb(0xD5D5DA), location: 0.38),
                .init(color: rgb(0xEEEEF1), location: 0.56),
                .init(color: rgb(0xC2C2C8), location: 1),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        static let ink = rgb(0x2C2C2E)
        static let engraved = rgb(0x3A3A3C)
        static let tagFill = rgb(0x1D1D1F)
        static let tagText = rgb(0xF5F5F7)
        static let chip = LinearGradient(colors: [rgb(0xF4F4F6), rgb(0xA9A9AF)], startPoint: .topLeading, endPoint: .bottomTrailing)
        static let chipLine = Color.black.opacity(0.25)
        static let sheen = Color.white.opacity(0.6)
        static let glare = Color.white.opacity(0.42)
        static let bevel = [Color.white.opacity(0.95), Color.black.opacity(0.09)]
        static let engraveHighlight = Color.white.opacity(0.88)
        static let grain = NSColor(white: 0, alpha: 0.022)
    }

    enum Celebration {
        static let flash = [Color.white, Color.white.opacity(0.6), Color.clear]

        static let lightStops: [Gradient.Stop] = [
            .init(color: .white.opacity(0.07), location: 0),
            .init(color: .white.opacity(0.07), location: 0.72),
            .init(color: .white.opacity(0.95), location: 0.86),
            .init(color: .white.opacity(0.35), location: 0.92),
            .init(color: Color(white: 0.43).opacity(0.1), location: 0.96),
            .init(color: .clear, location: 1),
        ]

        static let darkStops: [Gradient.Stop] = [
            .init(color: .white.opacity(0.05), location: 0),
            .init(color: .white.opacity(0.05), location: 0.72),
            .init(color: .white.opacity(0.42), location: 0.87),
            .init(color: .white.opacity(0.12), location: 0.93),
            .init(color: .clear, location: 1),
        ]
    }

    private static func rgb(_ hex: Int) -> Color {
        Color(nsColor: nsColor(hex))
    }

    private static func dynamic(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? nsColor(dark) : nsColor(light)
        })
    }

    private static func nsColor(_ hex: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

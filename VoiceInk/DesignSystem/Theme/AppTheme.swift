import SwiftUI

enum AppTheme {
    enum Accent {
        static let primary = Color.accentColor
        static let fillSubtle = primary.opacity(0.10)
        static let fill = primary.opacity(0.14)
        static let fillStrong = primary.opacity(0.28)
        static let border = primary.opacity(0.40)
        static let disabled = primary.opacity(0.50)
        static let foreground = primary.opacity(0.65)
        static let strong = primary.opacity(0.80)
        static let shadow = primary.opacity(0.20)
    }

    enum Surface {
        static let card = Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(white: isDark ? 0.20 : 0.94, alpha: 1)
        })
        static let materialCard = card
        static let subtle = Color.primary.opacity(0.06)
        static let controlActive = Color.secondary.opacity(0.14)
        static let control = Color(nsColor: .controlBackgroundColor)
        static let window = Color(nsColor: .windowBackgroundColor)
        static let textBackground = Color(nsColor: .textBackgroundColor)
        static let scrim = Color.black.opacity(0.12)
        static let logoTile = Color.white.opacity(0.92)
        static let clear = Color.clear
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
        static let subtle = Color(nsColor: .separatorColor).opacity(0.28)
        static let card = Color(nsColor: .separatorColor).opacity(0.35)
        static let control = Color(nsColor: .separatorColor)
        static let tint = Color.primary.opacity(0.12)
    }

    enum Selection {
        static let fill = Color.primary.opacity(0.10)
        static let border = Color.primary.opacity(0.14)
        static let foreground = Color.primary.opacity(0.78)
        static let unemphasized = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    }

    enum Status {
        static let success = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)
        static let positive = Color(nsColor: .systemGreen)
        static let info = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.75)
        static let infoStrong = Color(nsColor: .systemBlue)
        static let warning = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)
        static let warningStrong = Color(nsColor: .systemOrange)
        static let error = Color(nsColor: .systemRed)
        static let neutral = Color(nsColor: .systemGray)
    }

    enum Data {
        static let transcript = Color.indigo
        static let audio = Color.teal
        static let enhancement = Color.mint
        static let purple = Color(nsColor: .systemPurple)
        static let yellow = Color(nsColor: .systemYellow)
        static let orange = Color(nsColor: .systemOrange)
    }

    enum Insights {
        static let page = neutral(light: 0.995, dark: 0.065)
        static let card = neutral(light: 0.955, dark: 0.105)
        static let elevated = neutral(light: 1.0, dark: 0.145)
        static let hover = Color.primary.opacity(0.045)
        static let border = AppTheme.Border.tint
        static let productivity = Color(nsColor: .systemBlue)
        static let activity = Color(nsColor: .systemTeal)
        static let selection = productivity.opacity(0.12)
        static let selectionText = dynamic(
            light: NSColor(srgbRed: 0.10, green: 0.32, blue: 0.66, alpha: 1),
            dark: NSColor(srgbRed: 0.42, green: 0.68, blue: 1.0, alpha: 1)
        )
        static let grid = Color.primary.opacity(0.075)

        private static func neutral(light: CGFloat, dark: CGFloat) -> Color {
            dynamic(light: NSColor(white: light, alpha: 1), dark: NSColor(white: dark, alpha: 1))
        }

        private static func dynamic(light: NSColor, dark: NSColor) -> Color {
            Color(
                nsColor: NSColor(name: nil) { appearance in
                    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    return isDark ? dark : light
                })
        }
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
        static let dashboard = Color(nsColor: .systemOrange)
        static let modes = Color(nsColor: .systemIndigo)
        static let models = Color(nsColor: .systemBrown)
        static let audio = Color(nsColor: .systemPink)
        static let history = Color(nsColor: .systemPink)
        static let dictionary = Color(nsColor: .systemBlue)
        static let transcribeAudio = Color(red: 0.86, green: 0.32, blue: 0.27)
        static let fallback = Color(nsColor: .systemGray)
    }

    enum Waveform {
        static let hoverBubble = Color.primary.opacity(0.74)
        static let hoverMarker = Color.primary.opacity(0.68)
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

    enum Action {
        static let primaryFill = Accent.primary
        static let primaryForeground = Text.onAccent
        static let destructiveFill = Color(nsColor: .systemRed)
        static let destructiveForeground = Text.onAccent
        static let secondaryForeground = Text.primary
        static let disabledFill = Surface.controlActive
        static let disabledForeground = Text.disabled
    }

    enum Radius {
        static let control: CGFloat = 16
        static let card: CGFloat = 16
        static let pill: CGFloat = 16
        static let small: CGFloat = 6
        static let medium: CGFloat = 10
        static let large: CGFloat = 14
        static let xlarge: CGFloat = 20
    }
}

/// Sizes above Apple's text styles, only for big numbers and headlines on the Dashboard and onboarding.
enum DisplayFontSize {
    static let small: CGFloat = 30
    static let medium: CGFloat = 40
    static let large: CGFloat = 52
}

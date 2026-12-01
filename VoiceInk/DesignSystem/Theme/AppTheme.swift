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
        static let card = Color.secondary.opacity(0.10)
        static let materialCard = Color(nsColor: .controlBackgroundColor).opacity(0.50)
        static let subtle = Color.primary.opacity(0.06)
        static let controlActive = Color.secondary.opacity(0.14)
        static let control = Color(nsColor: .controlBackgroundColor)
        static let window = Color(nsColor: .windowBackgroundColor)
        static let sidePanelOverlay = Color(nsColor: .windowBackgroundColor).opacity(0.50)
        static let clear = Color.clear
    }

    /// A grouped list card, styled like a grouped form section: near-opaque and lifted in light
    /// mode, a faint lighter area in dark mode.
    enum GroupedCard {
        static let fill = dynamic(light: NSColor(white: 1, alpha: 0.94), dark: NSColor(white: 1, alpha: 0.075))
        static let border = dynamic(light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.09))
        static let shadow = dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 0, alpha: 0))

        private static func dynamic(light: NSColor, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            })
        }
    }

    enum Border {
        static let subtle = Color(nsColor: .separatorColor).opacity(0.28)
        static let card = Color(nsColor: .separatorColor).opacity(0.35)
        static let control = Color(nsColor: .separatorColor)
        static let tint = Color.primary.opacity(0.12)
        static let sidePanelOuter = Color.white.opacity(0.12)
    }

    enum Selection {
        static let fill = Color.primary.opacity(0.10)
        static let border = Color.primary.opacity(0.14)
        static let foreground = Color.primary.opacity(0.78)
    }

    enum Status {
        static let success = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)
        static let positive = Color(nsColor: .systemGreen)
        static let info = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.75)
        static let infoStrong = Color(nsColor: .systemBlue)
        static let warning = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)
        static let warningStrong = Color(nsColor: .systemOrange)
        static let error = Color(nsColor: .systemRed)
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
        static let elevated = neutral(light: 1.0, dark: 0.145)
        static let hover = Color.primary.opacity(0.045)
        /// Groove behind rings and dials.
        static let groove = Color.primary.opacity(0.055)

        private static func neutral(light: CGFloat, dark: CGFloat) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    ? NSColor(white: dark, alpha: 1)
                    : NSColor(white: light, alpha: 1)
            })
        }
    }

    enum Dashboard {
        static let blue = dynamic(light: 0x3043FF, dark: 0x4252FF)
        static let blueSoft = dynamic(light: 0x6A78FF, dark: 0x7280FF)
        static let blueDeep = dynamic(light: 0x2536E8, dark: 0x2635D6)
        static let violet = rgb(0x7B4DFF)
        static let lime = rgb(0xD8FF5C)
        static let limeDeep = rgb(0xC3F03A)
        static let limeEdge = rgb(0x9FC420)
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
        static let typingBar = dynamic(light: 0xC9CAD6, dark: 0x585A6C)
        static let timeTokenFill = dynamic(light: 0x0F1024, dark: 0xFFFFFF)
        static let timeTokenText = dynamic(light: 0xFFFFFF, dark: 0x0F1024)
        static let timeTokenIcon = dynamic(light: 0xD8FF5C, dark: 0x3043FF)
        static let tileRadius: CGFloat = 20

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
        static let dictionary = Color(nsColor: .systemBlue)
        static let transcribeAudio = Color(red: 0.86, green: 0.32, blue: 0.27)
        static let fallback = Color(nsColor: .systemGray)
        static let license = Color(nsColor: .systemGreen)
    }

    enum Waveform {
        static let hoverBubble = Color.primary.opacity(0.74)
        static let hoverMarker = Color.primary.opacity(0.68)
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
        static let control: CGFloat = 14
        static let card: CGFloat = 12
        static let pill: CGFloat = 22
    }
}

import SwiftUI

struct YearInReviewTheme {
    let ink: Color
    let softInk: Color
    let paper: Color
    let digits: [Color]

    init(isDark: Bool) {
        if isDark {
            ink = .white
            softInk = Color(red: 0.79, green: 0.80, blue: 0.94)
            paper = Color(red: 0.02, green: 0.02, blue: 0.052)
            digits = [
                Color(red: 0.52, green: 0.59, blue: 1), Color(red: 0.74, green: 0.57, blue: 1),
                Color(red: 1, green: 0.58, blue: 0.79), Color(red: 1, green: 0.74, blue: 0.36),
            ]
        } else {
            ink = Color(red: 0.07, green: 0.07, blue: 0.17)
            softInk = Color(red: 0.32, green: 0.33, blue: 0.47)
            paper = Color(red: 0.955, green: 0.957, blue: 0.985)
            digits = [
                Color(red: 0.19, green: 0.26, blue: 1), Color(red: 0.48, green: 0.27, blue: 0.96),
                Color(red: 0.84, green: 0.20, blue: 0.50), Color(red: 0.78, green: 0.36, blue: 0.05),
            ]
        }
    }

    init(_ scheme: ColorScheme) { self.init(isDark: scheme == .dark) }
}

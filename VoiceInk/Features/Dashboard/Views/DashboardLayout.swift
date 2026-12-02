import CoreGraphics

enum DashboardLayout {
    static let sectionSpacing: CGFloat = 22
    static let columnSpacing: CGFloat = 18
    static let pageHorizontalPadding: CGFloat = 24
    static let pageVerticalPadding: CGFloat = 28
    static let contentBottomOffset: CGFloat = 56
    static let footerTopSpacing: CGFloat = 20
    static let footerButtonHeight: CGFloat = 36
    /// The page stops growing past this and stays centred.
    static let maximumContentWidth: CGFloat = 1100

    static func contentWidth(for availableWidth: CGFloat) -> CGFloat {
        min(max(0, availableWidth - (pageHorizontalPadding * 2)), maximumContentWidth)
    }
}

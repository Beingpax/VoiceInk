import AppKit

/// Where the card points from. `y` is measured down from the top of the card.
struct PermissionGuidePointer: Equatable {
    enum Side {
        case left
        case right

        var opposite: Side { self == .left ? .right : .left }
    }

    let side: Side
    let y: CGFloat

    static let length: CGFloat = 8
    static let height: CGFloat = 18
}

struct PermissionGuidePlacement: Equatable {
    let frame: CGRect
    let pointer: PermissionGuidePointer?
}

enum PermissionGuideLayout {
    private static let gap: CGFloat = 12
    private static let pointerGap: CGFloat = 4
    private static let screenMargin: CGFloat = 8
    // Keeps the pointer off the card's rounded corners.
    private static let pointerInset: CGFloat = 30

    /// Beside the window where the step happens, on the preferred side when it fits.
    /// `extraHeight` grows the card downward, so what was clicked stays under the pointer.
    static func placement(
        forCard size: CGSize,
        extraHeight: CGFloat = 0,
        beside window: CGRect,
        pointingAt target: CGFloat?,
        prefers preferred: PermissionGuidePointer.Side,
        in screen: CGRect
    ) -> PermissionGuidePlacement {
        let room = screen.insetBy(dx: screenMargin, dy: screenMargin)
        let width = size.width + (target == nil ? 0 : PermissionGuidePointer.length)
        let distance = target == nil ? gap : pointerGap

        func x(on side: PermissionGuidePointer.Side) -> CGFloat {
            side == .left ? window.minX - distance - width : window.maxX + distance
        }
        let fits = x(on: preferred) >= room.minX && x(on: preferred) + width <= room.maxX
        let side = fits ? preferred : preferred.opposite

        // Centered on the target, without hanging far past the window's ends.
        let highest = window.maxY - size.height
        let centered = target.map { $0 - size.height / 2 } ?? highest
        let y = min(max(centered, min(window.minY - gap, highest)), highest)
        let top = min(y + size.height, room.maxY)
        let height = size.height + extraHeight
        let frame = CGRect(
            x: max(min(x(on: side), room.maxX - width), room.minX),
            y: max(top - height, room.minY),
            width: width,
            height: height
        )

        let pointer = target.map { target in
            PermissionGuidePointer(
                // A card on the left points right, and the other way around.
                side: side.opposite,
                y: max(min(frame.maxY - target, height - pointerInset), pointerInset)
            )
        }
        return PermissionGuidePlacement(frame: frame, pointer: pointer)
    }
}

extension PermissionGuideStep {
    /// The real button to circle, for windows that always keep it in the same corner.
    func buttonFrame(in window: CGRect) -> CGRect? {
        switch self {
        case .overrideProtections:
            return Self.footerButtonFrame(.overrideProtections, isLeading: true, in: window)
        case .confirmItems:
            return Self.footerButtonFrame(.allowOverride, isLeading: true, in: window)
        case .pickAppInPicker:
            return Self.footerButtonFrame(.add, isLeading: false, in: window)
        case .leaveChooseApps:
            return Self.footerButtonFrame(.done, isLeading: false, in: window)
        default:
            return nil
        }
    }

    /// The height the card points at, or nil when macOS can move the control around.
    func pointerTargetY(in window: CGRect) -> CGFloat? {
        // The OK buttons run down the right side of the review.
        self == .confirmItems ? window.midY : buttonFrame(in: window)?.midY
    }

    var preferredSide: PermissionGuidePointer.Side {
        self == .overrideProtections ? .left : .right
    }

    // Measured on macOS 27.4: 24 pt tall, 20 pt from the bottom, 12 pt of padding around the title.
    private static func footerButtonFrame(_ label: SystemSettingsLabel, isLeading: Bool, in window: CGRect) -> CGRect {
        let title = label.text as NSString
        let width = ceil(title.size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width) + 24
        let isOnLeft = isLeading != SystemSettingsLabel.isRightToLeft
        let inset: CGFloat = isLeading ? 20 : 32
        return CGRect(
            x: isOnLeft ? window.minX + inset : window.maxX - inset - width,
            y: window.minY + 20,
            width: width,
            height: 24
        )
    }
}

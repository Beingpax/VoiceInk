import SwiftUI

struct AppNotificationView: View {
    let title: String
    let type: NotificationType
    let countdown: NotificationCountdown
    let onClose: () -> Void
    let onTap: (() -> Void)?
    var actionButton: (label: String, action: () -> Void)? = nil
    var onHover: ((Bool) -> Void)? = nil

    enum NotificationType {
        case error
        case warning
        case info
        case success
        case copied

        var iconName: String {
            switch self {
            case .error: return "xmark.octagon.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .info: return "info.circle.fill"
            case .success: return "checkmark.circle.fill"
            case .copied: return "doc.on.clipboard.fill"
            }
        }

        var iconColor: Color {
            switch self {
            case .error: return AppTheme.Status.error
            case .warning: return AppTheme.Status.warning
            case .info: return AppTheme.Status.info
            case .success: return AppTheme.Status.success
            case .copied: return AppTheme.Status.info
            }
        }
    }

    var body: some View {
        ZStack {
            HStack(alignment: .center, spacing: 12) {
                // Type icon
                Image(systemName: type.iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(type.iconColor)
                    .frame(width: 20, height: 20)

                // Single message text
                Text(title)
                    .font(.system(size: 12))
                    .fontWeight(.medium)
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer()

                if let actionButton {
                    Button(action: {
                        actionButton.action()
                        onClose()
                    }) {
                        Text(actionButton.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 220, maxWidth: 750, minHeight: 44)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .fill(.clear)
                .background(
                    ZStack {
                        // Base dark background
                        Color.black.opacity(0.9)

                        // Subtle gradient overlay
                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.95),
                                Color(red: 0.15, green: 0.15, blue: 0.15).opacity(0.9),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        // Very subtle visual effect for depth
                        VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                            .opacity(0.05)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
                )
        )
        .overlay(
            // Subtle inner border
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
        )
        .overlay(
            VStack {
                Spacer()
                GeometryReader { geometry in
                    TimelineView(.animation(minimumInterval: nil, paused: countdown.isPaused)) { context in
                        Rectangle()
                            .fill(type.iconColor.opacity(0.8))
                            .frame(width: geometry.size.width * countdown.fraction(at: context.date), height: 2)
                    }
                }
                .frame(height: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
        )
        .contentShape(Rectangle())
        .background(HoverTracker { hovering in onHover?(hovering) })
        // A click anywhere runs the notification's action, if any, and dismisses it.
        .onTapGesture {
            onTap?()
            onClose()
        }
        .accessibilityAction(.escape) { onClose() }
    }
}

struct NotificationCountdown {
    let duration: TimeInterval
    var deadline: Date
    /// Set while paused, for example while the pointer is over the notification.
    var pausedRemaining: TimeInterval? = nil

    var isPaused: Bool { pausedRemaining != nil }

    func fraction(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        let remaining = pausedRemaining ?? max(0, deadline.timeIntervalSince(date))
        return min(1, remaining / duration)
    }
}

// Tracks the pointer even when VoiceInk is not the active app; never takes clicks.
private struct HoverTracker: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = onChange
    }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self
            ))
        }

        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

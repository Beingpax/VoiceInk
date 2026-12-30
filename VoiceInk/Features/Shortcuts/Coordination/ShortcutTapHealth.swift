import Foundation

/// Switches taps to listen-only after repeated timeouts. Used only on the tap thread.
final class ShortcutTapHealth: @unchecked Sendable {
    static let shared = ShortcutTapHealth()

    static let timeoutLimit = 3
    static let timeoutWindow: TimeInterval = 120
    /// Timeouts from different taps this close together count as one stall.
    static let incidentGap: TimeInterval = 10
    static let initialFallback: TimeInterval = 30
    static let maximumFallback: TimeInterval = 300
    /// A timeout this soon after a fallback starts another.
    static let probation: TimeInterval = 300

    private var recentTimeouts: [TimeInterval] = []
    private var lastTimeoutOwner: ObjectIdentifier?
    private var fallbackEndsAt: TimeInterval?
    private var nextFallback = ShortcutTapHealth.initialFallback
    private var fallbackObservers: [ObjectIdentifier: () -> Void] = [:]

    func requiresListenOnly(at now: TimeInterval) -> Bool {
        fallbackEndsAt.map { now < $0 } ?? false
    }

    func observeFallback(_ owner: AnyObject, _ handler: @escaping () -> Void) {
        fallbackObservers[ObjectIdentifier(owner)] = handler
    }

    func removeObserver(_ owner: AnyObject) {
        fallbackObservers[ObjectIdentifier(owner)] = nil
    }

    func recordTimeout(from owner: AnyObject, at now: TimeInterval) {
        guard !requiresListenOnly(at: now) else { return }
        if let fallbackEndsAt {
            if now - fallbackEndsAt < Self.probation {
                beginFallback(at: now)
                return
            }
            self.fallbackEndsAt = nil
            nextFallback = Self.initialFallback
        }
        let ownerID = ObjectIdentifier(owner)
        if let last = recentTimeouts.last, ownerID != lastTimeoutOwner, now - last < Self.incidentGap { return }
        lastTimeoutOwner = ownerID
        recentTimeouts = recentTimeouts.filter { now - $0 < Self.timeoutWindow } + [now]
        if recentTimeouts.count >= Self.timeoutLimit { beginFallback(at: now) }
    }

    func beginFallback(at now: TimeInterval) {
        let duration = nextFallback
        fallbackEndsAt = now + duration
        nextFallback = min(duration * 2, Self.maximumFallback)
        recentTimeouts.removeAll()
        ShortcutDiagnostics.error("tap health=listen-only seconds=\(Int(duration))")
        for notify in Array(fallbackObservers.values) { notify() }
    }
}

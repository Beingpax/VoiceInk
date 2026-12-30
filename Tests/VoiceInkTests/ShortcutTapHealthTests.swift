import AppKit
import Carbon.HIToolbox
import Testing
@testable import VoiceInk

struct ShortcutTapHealthTests {
    @Test func theThirdTimeoutStartsAFallback() {
        let health = ShortcutTapHealth()
        health.recordTimeout(from: health, at: 1000)
        health.recordTimeout(from: health, at: 1017)
        #expect(!health.requiresListenOnly(at: 1017))
        health.recordTimeout(from: health, at: 1034)
        #expect(health.requiresListenOnly(at: 1034))
        #expect(health.requiresListenOnly(at: 1063))
        #expect(!health.requiresListenOnly(at: 1064))
    }

    @Test func reportsOfOneStallCountOnce() {
        let health = ShortcutTapHealth()
        let owners = [NSObject(), NSObject(), NSObject()]
        for (index, owner) in owners.enumerated() { health.recordTimeout(from: owner, at: 1000 + Double(index) * 4) }
        #expect(!health.requiresListenOnly(at: 1009))
    }

    @Test func oneTapFailingRepeatedlyStartsAFallbackQuickly() {
        let health = ShortcutTapHealth()
        for time in [1000.0, 1001.5, 1003] { health.recordTimeout(from: health, at: time) }
        #expect(health.requiresListenOnly(at: 1003))
    }

    @Test func occasionalTimeoutsDoNotStartAFallback() {
        let health = ShortcutTapHealth()
        for time in [1000.0, 1100, 1200, 1300] { health.recordTimeout(from: health, at: time) }
        #expect(!health.requiresListenOnly(at: 1300))
    }

    @Test func aTimeoutSoonAfterAFallbackStartsALongerOne() {
        let health = ShortcutTapHealth()
        health.beginFallback(at: 1000)
        health.recordTimeout(from: health, at: 1040)
        #expect(health.requiresListenOnly(at: 1099))
        #expect(!health.requiresListenOnly(at: 1100))
    }

    @Test func aQuietPeriodRestoresTheNormalLimit() {
        let health = ShortcutTapHealth()
        health.beginFallback(at: 1000)
        health.recordTimeout(from: health, at: 1400)
        #expect(!health.requiresListenOnly(at: 1400))
    }

    @Test func fallbacksStopGrowingAtTheMaximum() {
        let health = ShortcutTapHealth()
        for _ in 0..<10 { health.beginFallback(at: 1000) }
        #expect(health.requiresListenOnly(at: 1299))
        #expect(!health.requiresListenOnly(at: 1300))
    }

    @MainActor
    @Test func repeatedTimeoutsReplaceTheTapWithAListenOnlyOne() throws {
        let health = ShortcutTapHealth()
        let taps = FakeTaps()
        let monitor = Self.monitor(health: health, taps: taps)
        defer { monitor.stop() }
        Self.start(monitor)
        #expect(taps.modes == [true])

        let event = try #require(CGEvent(source: nil))
        ShortcutEventTapThread.shared.performAndWait {
            let now = ProcessInfo.processInfo.systemUptime
            health.recordTimeout(from: health, at: now - 40)
            health.recordTimeout(from: health, at: now - 20)
            taps.all[0].isEnabled = false
            _ = taps.all[0].handler(.tapDisabledByTimeout, event)
        }

        #expect(taps.modes == [true, false])
        #expect(!taps.all[0].isValid)
        #expect(taps.all[1].isEnabled)
    }

    @MainActor
    @Test func aSingleTimeoutReEnablesTheSameTap() throws {
        let taps = FakeTaps()
        let monitor = Self.monitor(health: ShortcutTapHealth(), taps: taps)
        defer { monitor.stop() }
        Self.start(monitor)

        let event = try #require(CGEvent(source: nil))
        ShortcutEventTapThread.shared.performAndWait {
            taps.all[0].isEnabled = false
            _ = taps.all[0].handler(.tapDisabledByTimeout, event)
        }

        #expect(taps.modes == [true])
        #expect(taps.all[0].isEnabled)
    }

    @MainActor
    @Test func aFallbackSwitchesEveryMonitor() {
        let health = ShortcutTapHealth()
        let first = FakeTaps()
        let second = FakeTaps()
        let monitors = [Self.monitor(health: health, taps: first), Self.monitor(health: health, taps: second)]
        defer { monitors.forEach { $0.stop() } }
        for monitor in monitors { Self.start(monitor) }

        ShortcutEventTapThread.shared.performAndWait {
            health.beginFallback(at: ProcessInfo.processInfo.systemUptime)
        }

        #expect(first.modes == [true, false])
        #expect(second.modes == [true, false])
    }

    @MainActor
    private static func monitor(health: ShortcutTapHealth, taps: FakeTaps) -> ShortcutMonitor {
        ShortcutMonitor(
            owner: "test-\(UUID().uuidString)",
            makeEventTap: { taps.make(blocksInput: $1, handler: $2) },
            tapHealth: health,
            isKeyDown: { _ in false },
            isShortcutPressed: { _ in false },
            allowsInput: { true },
            allowsDispatch: { true },
            workspaceNotificationCenter: NotificationCenter()
        )
    }

    @MainActor
    private static func start(_ monitor: ShortcutMonitor) {
        let rightShift = Shortcut(kind: .modifierOnly, keyCode: UInt16(kVK_RightShift), modifierFlags: [.shift])
        monitor.start(
            shortcuts: [.primaryRecording: rightShift],
            onShortcutDown: { _, _ in },
            onShortcutUp: { _, _ in }
        )
    }
}

/// Changed only on the tap thread.
private final class FakeTaps: @unchecked Sendable {
    private(set) var all: [FakeTap] = []
    var modes: [Bool] { all.map(\.blocksInput) }

    func make(blocksInput: Bool, handler: @escaping @Sendable (CGEventType, CGEvent) -> Bool) -> FakeTap {
        let tap = FakeTap(blocksInput: blocksInput, handler: handler)
        all.append(tap)
        return tap
    }
}

private final class FakeTap: ShortcutEventTap {
    let blocksInput: Bool
    let handler: @Sendable (CGEventType, CGEvent) -> Bool
    var isValid = true
    var isEnabled = true

    init(blocksInput: Bool, handler: @escaping @Sendable (CGEventType, CGEvent) -> Bool) {
        self.blocksInput = blocksInput
        self.handler = handler
    }

    func enable() { isEnabled = true }

    func stop() {
        isValid = false
        isEnabled = false
    }
}

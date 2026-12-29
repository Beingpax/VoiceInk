import AppKit
import Testing
@testable import VoiceInk

struct MenuBarPanelTests {
    @MainActor
    @Test func panelJoinsFullScreenSpaces() {
        let panel = MenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200))

        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.level == .statusBar)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
    }

    @Test func panelPositionsBelowStatusItemAndClampsToScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = NSRect(x: 1300, y: 875, width: 24, height: 24)
        let size = NSSize(width: 300, height: 420)

        let frame = MenuBarPanelPositioning.frame(anchor: anchor, panelSize: size, screenFrame: screen)

        #expect(frame.width == size.width)
        #expect(frame.height == size.height)
        #expect(abs(frame.maxY - (anchor.minY - MenuBarPanelLayout.gap)) < 0.001)
        #expect(frame.maxX <= screen.maxX - MenuBarPanelLayout.screenMargin)
        #expect(frame.minX >= screen.minX + MenuBarPanelLayout.screenMargin)
    }

    @Test func panelPositionIsClampedOnTheLeftEdge() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = NSRect(x: 4, y: 875, width: 24, height: 24)
        let size = NSSize(width: 300, height: 420)

        let frame = MenuBarPanelPositioning.frame(anchor: anchor, panelSize: size, screenFrame: screen)

        #expect(frame.minX == screen.minX + MenuBarPanelLayout.screenMargin)
        #expect(abs(frame.maxY - (anchor.minY - MenuBarPanelLayout.gap)) < 0.001)
    }
}

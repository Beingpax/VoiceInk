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

    @MainActor
    @Test func panelRoutesKeyboardEvents() throws {
        let panel = MenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200))
        var escaped = false
        var handledKeyCodes: [UInt16] = []

        panel.onEscape = { escaped = true }
        panel.onKeyDown = { event in
            handledKeyCodes.append(event.keyCode)
            return true
        }

        func keyEvent(_ keyCode: UInt16, _ characters: String) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: [],
                    timestamp: 0,
                    windowNumber: 0,
                    context: nil,
                    characters: characters,
                    charactersIgnoringModifiers: characters,
                    isARepeat: false,
                    keyCode: keyCode
                )
            )
        }

        panel.sendEvent(try keyEvent(125, "\u{F701}"))
        panel.sendEvent(try keyEvent(36, "\r"))
        panel.sendEvent(try keyEvent(53, "\u{1b}"))

        #expect(handledKeyCodes == [125, 36])
        #expect(escaped)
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

    @Test func maximumPanelHeightFitsBetweenMenuBarAndScreenBottom() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = NSRect(x: 1300, y: 875, width: 24, height: 24)

        let height = MenuBarPanelPositioning.maximumPanelHeight(
            anchor: anchor,
            screenFrame: screen
        )

        #expect(
            abs(height - (anchor.minY - MenuBarPanelLayout.gap - MenuBarPanelLayout.screenMargin)) < 0.001
        )
    }

    @Test func maximumPanelHeightIsBoundedByTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let offscreenAnchor = NSRect(x: 1300, y: 1200, width: 24, height: 24)

        let height = MenuBarPanelPositioning.maximumPanelHeight(
            anchor: offscreenAnchor,
            screenFrame: screen
        )

        #expect(height == screen.height - MenuBarPanelLayout.screenMargin * 2)
    }

    @Test func maximumPanelHeightHasMinimumForDegenerateSpace() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let bottomAnchor = NSRect(x: 100, y: 0, width: 24, height: 24)

        let height = MenuBarPanelPositioning.maximumPanelHeight(
            anchor: bottomAnchor,
            screenFrame: screen
        )

        #expect(height == MenuBarPanelLayout.minimumHeight)
    }
}

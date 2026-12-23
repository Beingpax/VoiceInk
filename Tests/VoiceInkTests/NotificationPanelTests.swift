import AppKit
import Testing
@testable import VoiceInk

struct NotificationPanelTests {
    @MainActor
    @Test func panelDrivesHostedContentSize() throws {
        let panel = NotificationManager.shared.makePanel()
        let container = try #require(panel.contentView)
        // A root NSHostingView can resize its own window during layout.
        #expect(type(of: container) == NSView.self)
        let host = try #require(container.subviews.first)

        let sizes = [
            NSSize(width: 567, height: 54),
            NSSize(width: 231, height: 54),
            NSSize(width: 750, height: 76)
        ]
        for size in sizes {
            panel.setContentSize(size)
            panel.layoutIfNeeded()
            #expect(panel.frame.size == size)
            #expect(host.frame == container.bounds)
        }
    }
}

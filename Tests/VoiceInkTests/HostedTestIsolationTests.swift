import Testing
@testable import VoiceInk

struct HostedTestIsolationTests {
    // The app hosting these tests switches to an in-memory store and skips launch migrations
    // only when it detects the XCTest runner.
    @Test func hostAppDetectsTestRun() {
        #expect(VoiceInkApp.isRunningTests)
    }
}

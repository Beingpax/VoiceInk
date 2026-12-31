import Foundation
import Testing
@testable import VoiceInk

@MainActor
struct HostedTestIsolationTests {
    // The app hosting these tests switches to an in-memory store and skips launch migrations
    // only when it detects the XCTest runner.
    @Test func hostAppDetectsTestRun() {
        #expect(VoiceInkApp.isRunningTests)
    }

    @Test func hostAppSkipsRegistrationOfProductionDefaults() {
        let registeredDefaults = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
        #expect(registeredDefaults["restoreClipboardAfterPaste"] == nil)
    }

    @Test func hostAppSkipsProductionStartupActions() {
        VoiceInkApp.runProductionStartup {
            Issue.record("Production startup action ran inside the test host")
        }
    }
}

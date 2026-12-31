import Foundation
import Testing
@testable import VoiceInk

struct EnhancementTimeoutTests {
    @Test func timeoutsGoFromSecondsToTheLongestOneForCloudTranscription() {
        let options = EnhancementRequestSettings.timeoutOptions
        #expect(options == [3, 5, 7, 10, 15, 20, 30, 40, 50, 60, 120, 300, 600, 1_200, 1_800])
        #expect(options.contains(EnhancementRequestSettings.defaultTimeoutSeconds))
    }

    @Test(arguments: [
        (120, String(localized: "2 minutes")), (300, String(localized: "5 minutes")),
        (600, String(localized: "10 minutes")), (1_200, String(localized: "20 minutes")),
        (1_800, String(localized: "30 minutes")),
    ])
    func aLongTimeoutIsNamedInMinutes(seconds: Int, title: String) {
        #expect(EnhancementRequestSettings.title(forTimeout: seconds) == title)
    }

    @Test(arguments: [3, 7, 60])
    func aShortTimeoutIsNamedInSeconds(seconds: Int) {
        let title = String(format: String(localized: "%d seconds"), seconds)
        #expect(EnhancementRequestSettings.title(forTimeout: seconds) == title)
    }

    /// Every option the menu offers has a name of its own.
    @Test func noTwoTimeoutsLookTheSame() {
        let titles = EnhancementRequestSettings.timeoutOptions.map(EnhancementRequestSettings.title(forTimeout:))
        #expect(Set(titles).count == titles.count)
    }
}

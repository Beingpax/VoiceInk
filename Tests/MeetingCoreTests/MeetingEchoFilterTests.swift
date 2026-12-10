import XCTest
@testable import MeetingCore

final class MeetingEchoFilterTests: XCTestCase {
    private func seg(
        _ source: MeetingAudioSource, _ start: TimeInterval, _ end: TimeInterval, _ text: String
    ) throws -> MeetingTranscriptSegment {
        MeetingTranscriptSegment(
            source: source,
            range: try MeetingTimeRange(start: start, end: end),
            text: text,
            isFinal: true
        )
    }

    func testFiltersAcousticEchoWithProxyRoutingLag() throws {
        let system = try seg(.system, 10.0, 16.0, "Let's ship the release build after QA signs off.")
        let echo = try seg(.microphone, 10.25, 16.30, "Let's ship the release build after QA signs off.")
        let visible = MeetingEchoFilter.visibleSegments(from: [system, echo])
        XCTAssertEqual(visible, [system])
    }

    func testFiltersFuzzyAsrTypoAndRussianEcho() throws {
        let system = try seg(.system, 20.0, 26.0, "Давайте проверим конфигурацию Syncthing на сервере завтра.")
        let echo = try seg(.microphone, 20.3, 26.2, "Давайте проверим конфигурация SyncTing на сервере")
        XCTAssertTrue(MeetingEchoFilter.isEcho(echo, against: [system, echo]))
    }

    func testPreservesRealDoubleTalk() throws {
        let system = try seg(.system, 30.0, 38.0, "We should review the quarterly budget numbers before Friday.")
        let me = try seg(.microphone, 32.0, 36.0, "Hold on, I think we already sent that report yesterday.")
        let visible = MeetingEchoFilter.visibleSegments(from: [system, me])
        XCTAssertEqual(visible, [system, me])
    }

    func testPreservesSameWordsSpokenLaterOutsideWindow() throws {
        let system = try seg(.system, 10.0, 14.0, "Deploy the staging branch first.")
        let meLater = try seg(.microphone, 25.0, 29.0, "Deploy the staging branch first.")
        let visible = MeetingEchoFilter.visibleSegments(from: [system, meLater])
        XCTAssertEqual(visible, [system, meLater])
    }

    func testPreservesShortOneWordBackchannels() throws {
        let system = try seg(.system, 40.0, 45.0, "Yeah, okay, да, we can do that right now.")
        let yeah = try seg(.microphone, 41.0, 42.0, "Yeah.")
        let da = try seg(.microphone, 43.0, 43.5, "Да")
        let visible = MeetingEchoFilter.visibleSegments(from: [system, yeah, da])
        XCTAssertEqual(visible, [system, yeah, da])
    }

    func testTwoWordContiguousEchoFilteredButDistantWordsPreserved() throws {
        let system = try seg(
            .system, 50.0, 60.0,
            "First we check the database schema, then after lunch we run the migration scripts in production."
        )
        let contiguousEcho = try seg(.microphone, 51.0, 53.0, "database schema")
        let distantCoincidence = try seg(.microphone, 54.0, 56.0, "First production")
        let visible = MeetingEchoFilter.visibleSegments(from: [system, contiguousEcho, distantCoincidence])
        XCTAssertEqual(visible, [system, distantCoincidence])
    }

    func testExportsExcludeEchoWhileSessionKeepsRawSegments() throws {
        var session = MeetingSession(title: "Sync")
        let system = try seg(.system, 1.0, 5.0, "Please check the deployment logs today.")
        let echo = try seg(.microphone, 1.2, 5.3, "Please check the deployment logs today.")
        let realMe = try seg(.microphone, 6.0, 9.0, "Sure, I will look right after this call.")
        try session.upsert(system)
        try session.upsert(echo)
        try session.upsert(realMe)
        try session.finish(at: 10.0)

        // Raw ASR segments remain intact in the session checkpoint.
        XCTAssertEqual(session.finalSegments.count, 3)

        let plain = MeetingTranscriptExport.text(session)
        XCTAssertTrue(plain.contains("Others: Please check the deployment logs today."))
        XCTAssertFalse(plain.contains("Me: Please check the deployment logs today."))
        XCTAssertTrue(plain.contains("Me: Sure, I will look right after this call."))

        let md = MeetingTranscriptExport.markdown(session)
        XCTAssertFalse(md.contains("**[00:00:01.200] Me**"))
        XCTAssertTrue(md.contains("**[00:00:06.000] Me**"))

        let jsonData = try MeetingTranscriptExport.json(session)
        let decoded = try JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]]
        XCTAssertEqual(decoded?.count, 2)
    }
}

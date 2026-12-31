import Testing
@testable import VoiceInk

struct FillerWordUnitTests {
    private func filter(_ text: String, language: String = "en") -> String {
        TranscriptionOutputFilter.filter(text, language: language, fillers: FillerWordManager.defaultFillerWords)
    }

    @Test(arguments: [
        ("Use a 3.5 mm drill bit.", "auto"),
        ("Use a 3.5 mm drill bit.", "en"),
        ("直径 8 mm。", "zh"),
        ("The gap is 8 mm.", "en"),
        ("The gap is 8 MM.", "en"),
        ("It is 1.6 mm thick and 100 mm wide.", "en"),
        ("A 3-mm bit fits.", "en"),
        ("Make it 2\tmm deeper.", "en"),
        ("Use 0,5 mm wire.", "de"),
        ("Use 8\u{00A0}mm screws.", "en"),
        ("Use 8\u{202F}mm screws.", "fr"),
        ("A 3\u{2011}mm bit fits.", "en"),
    ])
    func aUnitAfterANumberStays(text: String, language: String) {
        #expect(filter(text, language: language) == text)
    }

    @Test func aHesitationBesideAUnitIsStillRemoved() {
        #expect(filter("Hmm 8 mm is enough.") == "8 mm is enough.")
        #expect(filter("Mm. 8 mm.") == "8 mm.")
    }

    @Test func aHesitationBetweenANumberAndItsUnitGoesAndTheUnitStays() {
        #expect(filter("Use an 8 um mm bit.") == "Use an 8 mm bit.")
    }

    @Test func mmWithoutANumberIsStillAHesitation() {
        #expect(filter("Mm, I think so.") == "I think so.")
        #expect(filter("The gap is 8mm.") == "The gap is 8mm.")
    }

    @Test func aNumberAtTheEndOfAnotherLineOrSentenceDoesNotKeepMm() {
        #expect(filter("Room 8\nMm, I think so.") == "Room 8\nI think so.")
        #expect(filter("I have 3. Mm, I think so.") == "I have 3. I think so.")
    }

    @Test func otherFillersAfterANumberAreStillRemoved() {
        #expect(filter("I counted 3 um apples.") == "I counted 3 apples.")
        #expect(filter("Call me at 5 uh no 6.") == "Call me at 5 no 6.")
        #expect(filter("Room 101, hmm, is free.") == "Room 101, is free.")
    }
}

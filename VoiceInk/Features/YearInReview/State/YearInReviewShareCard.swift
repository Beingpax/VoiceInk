import Foundation

/// Never includes words, apps or modes.
struct YearInReviewShareCard: Equatable {
    struct Fact: Equatable {
        let value: String
        let caption: String
    }

    let headline: String
    let facts: [Fact]
}

extension YearInReviewStory {
    var shareCard: YearInReviewShareCard {
        let words = data.totalWords
        let streak = data.longestStreak.count
        return YearInReviewShareCard(
            headline: daypart.shareHeadline,
            facts: [
                .init(
                    value: words >= 10_000_000 ? Formatters.formattedCompactNumber(words) : words.formatted(),
                    caption: String(localized: "words, all out loud")),
                .init(value: savedTime, caption: String(localized: "of typing saved")),
                .init(
                    value: data.pages.formatted(), caption: String(localized: "pages, by talking")),
                streak >= 7
                    ? .init(value: String(localized: "\(streak) days"), caption: String(localized: "in a row"))
                    : .init(value: data.dailyWords[data.bestDay].formatted(), caption: String(localized: "words on my best day")),
            ])
    }
}

private extension YearInReviewDaypart {
    var shareHeadline: String {
        switch self {
        case .morning: return String(localized: "I’m a Morning Talker.")
        case .afternoon: return String(localized: "I’m an Afternoon Talker.")
        case .evening: return String(localized: "I’m an Evening Talker.")
        case .night: return String(localized: "I’m a Night Talker.")
        }
    }
}

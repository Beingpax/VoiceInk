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
            headline: String(localized: "I got \(savedTime) back."),
            facts: [
                .init(
                    value: words >= 10_000_000 ? Formatters.formattedCompactNumber(words) : words.formatted(),
                    caption: String(localized: "words spoken")),
                .init(
                    value: data.pages.formatted(), caption: String(localized: "pages written")),
                streak >= 7
                    ? .init(value: String(localized: "\(streak) days"), caption: String(localized: "longest streak"))
                    : .init(value: data.dailyWords[data.bestDay].formatted(), caption: String(localized: "words on my best day")),
                .init(value: data.activeHours, caption: String(localized: "my peak hours")),
            ])
    }
}

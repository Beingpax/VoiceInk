import Foundation
import simd

/// Raw values match `YearInReview.metal`.
enum YearInReviewShape: Int32 {
    case seed, cloud, city, streak, app, modes, words, book, speed, mac, hourglass, voiceType, year
}

struct YearInReviewLabel: Equatable {
    let text: String
    let position: SIMD3<Float>
    var isProminent = true
}

struct YearInReviewScene: Equatable {
    enum Layout {
        case center, bottom, leading
    }

    let shape: YearInReviewShape
    let layout: Layout
    var count: Int?
    let title: String
    let detail: String
    /// Yaw, pitch, distance, horizontal shift.
    let camera: SIMD4<Float>
    let tint: SIMD3<Float>
    var exposure: Float = 1
    var lift: Float = 0
    var labels: [YearInReviewLabel] = []

    func exposure(isDark: Bool) -> Float {
        guard !isDark else { return exposure }
        return shape == .cloud ? exposure * 0.32 : shape == .book ? exposure * 1.5 : exposure
    }

    var duration: TimeInterval {
        let text = ([title, detail] + labels.filter(\.isProminent).map(\.text)).joined()
        // Chinese and Japanese say more per character.
        let reading = text.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 0.16 : 0.055) }
        return max(6.5, 4 + reading)
    }
}

struct YearInReviewStory: Equatable {
    static let minimumOnDeviceShare = 0.8
    static let maximumStageSeconds = 2.0
    static let maximumLights = 500_000

    let data: YearInReviewData
    let daypart: YearInReviewDaypart
    let voiceTypeScene: YearInReviewScene
    let wordsPerLight: Int
    let savedShare: Float
    let scenes: [YearInReviewScene]

    init(data: YearInReviewData) {
        self.data = data
        daypart = YearInReviewDaypart(hourlyWords: data.hourlyWords)
        voiceTypeScene = Self.voiceType(data, daypart: daypart)
        wordsPerLight = max(1, (data.totalWords + Self.maximumLights - 1) / Self.maximumLights)
        savedShare = Float(min(1, max(0.1, data.savedTime / max(data.typingTime, 1))))

        var scenes = [Self.seed(data), Self.total(data), Self.city(data)]
        scenes += [Self.streak(data), Self.app(data), Self.modes(data), Self.words(data)].compactMap(\.self)
        scenes.append(Self.pages(data))
        scenes += [Self.speed(data), Self.mac(data)].compactMap(\.self)
        scenes += [Self.saved(data), voiceTypeScene, Self.finale(data)]
        self.scenes = scenes
    }

    var savedTime: String { Self.savedTimeText(data.savedTime) }
}

/// Where each day stands. Matches `cityShape` in the shader.
struct YearInReviewCity {
    let emptyDays: Int
    let weeks: Int
    let cell: Float
    private let dailyWords: [Int]
    private let most: Float

    init(_ data: YearInReviewData) {
        let weekday = data.calendar.component(.weekday, from: data.firstDay)
        emptyDays = (weekday - data.calendar.firstWeekday + 7) % 7
        weeks = (data.dailyWords.count + emptyDays + 6) / 7
        cell = min(0.3, 5 / Float(weeks))
        dailyWords = data.dailyWords
        most = Float(max(data.dailyWords[data.bestDay], 1))
    }

    func base(ofDay day: Int) -> SIMD3<Float> {
        let place = day + emptyDays
        return [(Float(place / 7) - Float(weeks - 1) / 2) * cell, -0.62, Float(place % 7 - 3) * cell]
    }

    func roof(ofDay day: Int) -> SIMD3<Float> {
        base(ofDay: day) + [0, 0.02 + 1.25 * pow(Float(dailyWords[day]) / most, 0.9), 0]
    }
}

// MARK: - Screens

private extension YearInReviewStory {
    static func seed(_ data: YearInReviewData) -> YearInReviewScene {
        let day = data.date(ofDay: data.firstActiveDay).formatted(.dateTime.day().month(.wide).year())
        let since = data.usingSince?.formatted(.dateTime.month(.wide).year())
        return YearInReviewScene(
            shape: .seed, layout: .bottom,
            title: since == nil
                ? String(localized: "It started with one word.")
                : String(localized: "Your \(String(data.year)) started with one word."),
            detail: since.map { String(localized: "\(day). You’ve been using VoiceInk since \($0).") } ?? day,
            camera: [0, 0, 3.6, 0], tint: [0.2, 0.25, 0.9]
        )
    }

    static func total(_ data: YearInReviewData) -> YearInReviewScene {
        YearInReviewScene(
            shape: .cloud, layout: .center, count: data.totalWords,
            title: String(localized: "words this year"),
            detail: String(localized: "You said every one of them."),
            camera: [0, 0.15, 3.3, 0], tint: [0.25, 0.2, 1]
        )
    }

    static func city(_ data: YearInReviewData) -> YearInReviewScene {
        let best = data.bestDay
        let city = YearInReviewCity(data), isLong = city.weeks > 14

        var labels: [YearInReviewLabel] = []
        let months = data.calendar.dateComponents(
            [.month], from: data.firstDay, to: data.date(ofDay: data.dailyWords.count - 1)
        ).month ?? 0
        for offset in 0...max(months, 0) {
            guard let month = data.calendar.date(byAdding: .month, value: offset, to: data.firstDay),
                let day = data.calendar.dateComponents([.day], from: data.firstDay, to: month).day
            else { continue }
            let middle = min(day + 14, data.dailyWords.count - 1)
            labels.append(YearInReviewLabel(
                text: month.formatted(.dateTime.month(.abbreviated)),
                position: [city.base(ofDay: middle).x, isLong ? -0.72 : -0.62, city.cell * (isLong ? 4 : 3.8) + (isLong ? 0.08 : 0)],
                isProminent: false))
        }
        labels.append(YearInReviewLabel(text: String(localized: "Your biggest day"), position: city.roof(ofDay: best) + [0, 0.2, 0]))

        let day = data.date(ofDay: best).formatted(.dateTime.day().month(.wide)).replacing(" ", with: "\u{00A0}")
        return YearInReviewScene(
            shape: .city, layout: .bottom,
            title: String(localized: "This is your whole year."),
            detail: String(
                localized: "\(day) was your biggest day, with \(data.dailyWords[best].formatted()) words."),
            camera: [-0.3, 0.46, isLong ? 4.2 : 4.7, 0], tint: [0.15, 0.2, 1], lift: isLong ? 0.22 : 0.28, labels: labels
        )
    }

    static func streak(_ data: YearInReviewData) -> YearInReviewScene? {
        let streak = data.longestStreak
        guard streak.count >= 5 else { return nil }
        let format = Date.FormatStyle.dateTime.day().month(.wide)
        let first = data.date(ofDay: streak.lowerBound).formatted(format)
        let last = data.date(ofDay: streak.upperBound - 1).formatted(format)
        return YearInReviewScene(
            shape: .streak, layout: .leading,
            title: String(localized: "\(streak.count) days in a row."),
            detail: String(localized: "You used VoiceInk every single day from \(first) to \(last). That was your longest streak."),
            camera: [0, 0.12, 3.9, 0.4], tint: [1, 0.35, 0.1]
        )
    }

    static func app(_ data: YearInReviewData) -> YearInReviewScene? {
        guard let app = data.topApp else { return nil }
        let share = app.share.formatted(.percent.precision(.fractionLength(0)))
        let since = app.since.formatted(.dateTime.day().month(.wide))
        return YearInReviewScene(
            shape: .app, layout: .leading,
            title: String(localized: "You dictated most in \(app.name)."),
            detail: String(localized: "\(share) of your words went there since \(since)."),
            camera: [-0.3, 0.16, 4, 0.4], tint: [0.1, 0.35, 1]
        )
    }

    static func modes(_ data: YearInReviewData) -> YearInReviewScene? {
        let modes = shownModes(data)
        guard modes.count >= 2 else { return nil }
        // The favorite stands in the middle. Matches `modesShape` in the shader.
        let isCrowded = modes.count > 3, step: Float = isCrowded ? 0.62 : 0.72
        let places = [0, -1, 1, -2, 2].map { (Float($0) + (modes.count.isMultiple(of: 2) ? 0.5 : 0)) * step }
        func short(_ name: String) -> String {
            let limit = isCrowded ? 11 : 20
            return name.count > limit ? name.prefix(limit - 1) + "…" : name
        }
        return YearInReviewScene(
            shape: .modes, layout: .leading,
            title: String(localized: "\(modes[0].name) was your favorite mode."),
            detail: String(
                localized:
                    "You used it for \(modes[0].count.formatted()) dictations. \(modes[1].name) came next with \(modes[1].count.formatted())."),
            camera: [0.12, 0.26, isCrowded ? 4.5 : 4.1, 0.4], tint: [0.45, 0.3, 0.7],
            labels: zip(zip(modes, places), modeHeights(data)).map { mode, height in
                YearInReviewLabel(text: "\(short(mode.0.name))\n\(mode.0.count.formatted())", position: [mode.1, height - 0.72, 0])
            }
        )
    }

    static func words(_ data: YearInReviewData) -> YearInReviewScene? {
        guard data.topWords.count >= 5, let top = data.topWords.first else { return nil }
        return YearInReviewScene(
            shape: .words, layout: .bottom,
            title: String(localized: "You really like the word “\(top.name)”."),
            detail: String(localized: "You said it \(top.count.formatted()) times."),
            camera: [0.08, 0.04, 3.45, 0], tint: [0.6, 0.3, 0.5], lift: 0.18
        )
    }

    static func pages(_ data: YearInReviewData) -> YearInReviewScene {
        YearInReviewScene(
            shape: .book, layout: .leading,
            title: String(localized: "You wrote \(data.pages.formatted()) pages."),
            detail: data.pages >= 1_000
                ? String(localized: "That is enough for \((data.pages / 400).formatted()) whole books, and you wrote it all just by talking.")
                : data.pages >= 400
                ? String(localized: "That is a very big book, and you wrote it just by talking.")
                : data.pages >= 100
                ? String(localized: "That is a whole book, and you wrote it just by talking.")
                : String(localized: "That is a short book, and you wrote it just by talking."),
            camera: [0.42, 0.72, 3.7, 0.38], tint: [0.3, 0.25, 1], exposure: 1.1
        )
    }

    static func speed(_ data: YearInReviewData) -> YearInReviewScene? {
        guard let hear = data.transcription, let polish = data.enhancement,
            hear.averageSeconds < maximumStageSeconds, polish.averageSeconds < maximumStageSeconds
        else { return nil }
        func text(_ seconds: Double) -> String { max(seconds, 0.1).formatted(.number.precision(.fractionLength(1))) }
        let hearText = text(hear.averageSeconds), polishText = text(polish.averageSeconds)
        return YearInReviewScene(
            shape: .speed, layout: .bottom,
            title: String(localized: "Your words were ready in \(text(hear.averageSeconds + polish.averageSeconds)) seconds."),
            detail: String(
                localized: "On average, VoiceInk took \(hearText) seconds to write down what you said and \(polishText) to polish it."),
            camera: [-0.42, 0.2, 4.3, 0], tint: [0.4, 0.2, 1], lift: 0.24,
            labels: [
                YearInReviewLabel(text: String(localized: "\(hear.model)\n\(hearText) seconds"), position: [-0.72, 0.9, 0]),
                YearInReviewLabel(text: String(localized: "\(polish.model)\n\(polishText) seconds"), position: [0.72, 0.9, 0]),
            ]
        )
    }

    static func mac(_ data: YearInReviewData) -> YearInReviewScene? {
        guard let share = data.onDeviceShare, share >= minimumOnDeviceShare else { return nil }
        // Round down so 99.6% never reads as all.
        let percent = (share * 100).rounded(.down) / 100
        return YearInReviewScene(
            shape: .mac, layout: .leading,
            title: percent >= 1
                ? String(localized: "All of your audio stayed on your Mac.")
                : String(
                    localized: "\(percent.formatted(.percent.precision(.fractionLength(0)))) of your audio stayed on your Mac."),
            detail: String(localized: "VoiceInk turned it into text right here, without sending it anywhere."),
            camera: [-0.34, 0.28, 4.3, 0.42], tint: [0.1, 0.4, 0.8], exposure: 1.1
        )
    }

    static func saved(_ data: YearInReviewData) -> YearInReviewScene {
        let hours = Int(data.savedTime / 3_600)
        let typing = Int((data.typingTime / 3_600).rounded()), talking = max(1, Int((data.talkTime / 3_600).rounded()))
        return YearInReviewScene(
            shape: .hourglass, layout: .leading,
            title: hours >= 48
                ? String(localized: "You got \(hours / 24) whole days back.")
                : String(localized: "You got \(hours) hours back."),
            detail: String(
                localized: "Typing all of this would have taken about \(typing) hours. You said it in \(talking)."),
            camera: [0, 0.16, 4, 0.4], tint: [0.5, 0.3, 0.6]
        )
    }

    static func voiceType(_ data: YearInReviewData, daypart: YearInReviewDaypart) -> YearInReviewScene {
        let hour = data.calendar.date(bySettingHour: data.peakHour, minute: 0, second: 0, of: data.firstDay) ?? data.firstDay
        var peak = hour.formatted(.dateTime.hour()).replacing(" ", with: "\u{00A0}")
        // 24-hour clocks need minutes to read as a time.
        if peak.allSatisfy(\.isNumber) { peak = hour.formatted(.dateTime.hour().minute()) }
        let share = daypart.share(of: data.hourlyWords).formatted(.percent.precision(.fractionLength(0)))
        return YearInReviewScene(
            shape: .voiceType, layout: .bottom,
            title: daypart.sentence,
            detail: daypart.detail(peak: peak, share: share),
            camera: [0, 0.12, 4, 0], tint: daypart.tint, lift: 0.1
        )
    }

    static func finale(_ data: YearInReviewData) -> YearInReviewScene {
        YearInReviewScene(
            shape: .year, layout: .bottom,
            title: String(localized: "You had a lot to say this year."),
            detail: String(
                localized:
                    "\(data.totalWords.formatted()) words. \(savedTimeText(data.savedTime)) saved. See you in \(String(data.year + 1))."),
            camera: [0, 0.05, 3.7, 0], tint: [0.45, 0.2, 0.9], exposure: 1.1, lift: 0.18
        )
    }

    static func savedTimeText(_ time: TimeInterval) -> String {
        let hours = Int(time / 3_600)
        return hours >= 48 ? String(localized: "\(hours / 24) days") : String(localized: "\(hours) hours")
    }
}

extension YearInReviewStory {
    static func shownModes(_ data: YearInReviewData) -> [YearInReviewData.Item] {
        let total = data.modes.reduce(0) { $0 + $1.count }
        return Array(data.modes.filter { $0.count * 100 >= total * 2 && $0.count > 0 }.prefix(5))
    }

    static func modeHeights(_ data: YearInReviewData) -> [Float] {
        let modes = shownModes(data)
        return modes.map { 0.2 + 1.4 * Float($0.count) / Float(max(modes[0].count, 1)) }
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.data == rhs.data }
}

private extension YearInReviewDaypart {
    var sentence: String {
        switch self {
        case .morning: return String(localized: "You’re a Morning Talker.")
        case .afternoon: return String(localized: "You’re an Afternoon Talker.")
        case .evening: return String(localized: "You’re an Evening Talker.")
        case .night: return String(localized: "You’re a Night Talker.")
        }
    }

    func detail(peak: String, share: String) -> String {
        switch self {
        case .morning: return String(localized: "You talk most around \(peak), and \(share) of your words came in the morning.")
        case .afternoon: return String(localized: "You talk most around \(peak), and \(share) of your words came in the afternoon.")
        case .evening: return String(localized: "You talk most around \(peak), and \(share) of your words came in the evening.")
        case .night: return String(localized: "You talk most around \(peak), and \(share) of your words came late at night.")
        }
    }

    var tint: SIMD3<Float> {
        switch self {
        case .morning: return [1, 0.35, 0.25]
        case .afternoon: return [1, 0.5, 0.15]
        case .evening: return [0.9, 0.2, 0.45]
        case .night: return [0.3, 0.35, 1]
        }
    }
}

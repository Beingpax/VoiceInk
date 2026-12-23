import Foundation
import NaturalLanguage
import SwiftData

enum YearInReviewLoader {
    static func load(year: Int, from container: ModelContainer) async throws -> YearInReviewData? {
        let task = Task.detached(priority: .userInitiated) { () throws -> YearInReviewData? in
            var data = try totals(for: year, from: container)
            if let loaded = data {
                data?.topWords = try YearInReviewWords.mostUsed(in: loaded, from: container)
            }
            return data
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func totals(for year: Int, from container: ModelContainer) throws -> YearInReviewData? {
        let calendar = DashboardPeriodWindows.dashboardCalendar()
        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
            let end = calendar.date(byAdding: .year, value: 1, to: start)
        else { return nil }

        var words: [Date: Int] = [:]
        var hours = [Int](repeating: 0, count: 24)
        var modes: [String: Int] = [:]
        var apps: [String: (name: String, words: Int)] = [:]
        var firstAppDate: Date?
        var talkTime: TimeInterval = 0
        var audioByModel: [String: TimeInterval] = [:]
        var transcription = StageTotals()
        var enhancement = StageTotals()

        let batchSize = 5_000
        var offset = 0
        while true {
            try Task.checkCancellation()
            // A context per batch keeps memory low.
            let count = try autoreleasepool { () throws -> Int in
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<SessionMetric>(
                    predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end },
                    sortBy: [SortDescriptor(\.timestamp)]
                )
                descriptor.fetchLimit = batchSize
                descriptor.fetchOffset = offset
                let metrics = try context.fetch(descriptor)
                for metric in metrics {
                    let date = metric.timestamp
                    let wordCount = max(metric.wordCount, 0)
                    words[calendar.startOfDay(for: date), default: 0] += wordCount
                    hours[calendar.component(.hour, from: date)] += wordCount
                    talkTime += max(metric.audioDuration, 0)

                    if wordCount > 0, let mode = name(metric.modeName) {
                        modes[mode, default: 0] += 1
                    }
                    if let bundleID = name(metric.targetAppBundleID) {
                        firstAppDate = firstAppDate ?? date
                        apps[bundleID, default: (bundleID, 0)].words += wordCount
                        if let appName = name(metric.targetAppName) {
                            apps[bundleID]?.name = appName
                        }
                    }
                    if let model = name(metric.transcriptionModelName) {
                        audioByModel[model, default: 0] += max(metric.audioDuration, 0)
                        transcription.add(metric.transcriptionDuration, model: model)
                    }
                    if let model = name(metric.aiEnhancementModelName) {
                        enhancement.add(metric.enhancementDuration, model: model)
                    }
                }
                return metrics.count
            }
            if count < batchSize { break }
            offset += count
        }

        guard let firstActive = words.filter({ $0.value > 0 }).keys.min(),
            let firstDay = calendar.dateInterval(of: .month, for: firstActive)?.start
        else { return nil }
        let lastDay = min(calendar.startOfDay(for: Date()), calendar.date(byAdding: .day, value: -1, to: end) ?? end)
        let dayCount = (calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0) + 1

        let audio = audioByModel.values.reduce(0, +)
        let localAudio = audioByModel.reduce(0) {
            $0 + (ModelLocality.isOnDevice(transcriptionModelName: $1.key) ? $1.value : 0)
        }
        let appWords = apps.values.reduce(0) { $0 + $1.words }

        return YearInReviewData(
            year: year,
            firstDay: firstDay,
            calendar: calendar,
            dailyWords: (0..<max(dayCount, 1)).map { index in
                calendar.date(byAdding: .day, value: index, to: firstDay).flatMap { words[$0] } ?? 0
            },
            hourlyWords: hours,
            talkTime: talkTime,
            usingSince: try firstDictation(before: start, from: container),
            onDeviceShare: audio > 0 ? localAudio / audio : nil,
            modes: modes.map { YearInReviewData.Item(name: $0.key, count: $0.value) }
                .sorted { ($0.count, $1.name) > ($1.count, $0.name) },
            topApp: apps.max { $0.value.words < $1.value.words }.flatMap { entry in
                guard appWords >= 1_000, let firstAppDate else { return nil }
                return YearInReviewData.TopApp(
                    bundleID: entry.key,
                    name: entry.value.name,
                    share: Double(entry.value.words) / Double(appWords),
                    since: firstAppDate
                )
            },
            transcription: transcription.stage,
            enhancement: enhancement.stage
        )
    }

    private static func firstDictation(before date: Date, from container: ModelContainer) throws -> Date? {
        var descriptor = FetchDescriptor<SessionMetric>(
            predicate: #Predicate { $0.timestamp < date && $0.wordCount > 0 }, sortBy: [SortDescriptor(\.timestamp)])
        descriptor.fetchLimit = 1
        let context = ModelContext(container)
        // Reading the record needs a live context.
        return try withExtendedLifetime(context) { try context.fetch(descriptor).first?.timestamp }
    }

    private static func name(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private struct StageTotals {
        private var seconds: TimeInterval = 0
        private var count = 0
        private var uses: [String: Int] = [:]

        mutating func add(_ duration: TimeInterval?, model: String) {
            guard let duration, duration > 0 else { return }
            seconds += duration
            count += 1
            uses[model, default: 0] += 1
        }

        var stage: YearInReviewData.Stage? {
            guard count >= 20, let model = uses.max(by: { $0.value < $1.value })?.key else { return nil }
            return YearInReviewData.Stage(model: model, averageSeconds: seconds / Double(count))
        }
    }
}

enum YearInReviewWords {
    private static let minimumTranscripts = 100
    private static let minimumUses = 15
    private static let sampledTranscripts = 500
    private static let sampledCharacters = 1_200

    static func mostUsed(in data: YearInReviewData, from container: ModelContainer) throws -> [YearInReviewData.Item] {
        let completed = TranscriptionStatus.completed.rawValue
        let start = data.firstDay, end = data.date(ofDay: data.dailyWords.count)
        let total = try ModelContext(container).fetchCount(
            FetchDescriptor<Transcription>(
                predicate: #Predicate {
                    $0.timestamp >= start && $0.timestamp < end && $0.transcriptionStatus == completed
                }))
        guard total >= minimumTranscripts else { return [] }

        let sampleStep = max(1, total / sampledTranscripts)
        let counter = YearInReviewWordCounter()
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        var kinds: [String: (meaningful: Int, other: Int)] = [:]
        var transcripts = 0

        // Paging by offset would re-sort every transcript.
        for day in stride(from: 0, to: data.dailyWords.count, by: 7) {
            try Task.checkCancellation()
            try autoreleasepool {
                let weekStart = data.date(ofDay: day), weekEnd = min(data.date(ofDay: day + 7), end)
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<Transcription>(
                    predicate: #Predicate {
                        $0.timestamp >= weekStart && $0.timestamp < weekEnd && $0.transcriptionStatus == completed
                    })
                descriptor.propertiesToFetch = [\.text]
                for record in try context.fetch(descriptor) {
                    let text = record.text
                    counter.add(text)
                    if transcripts % sampleStep == 0 {
                        tag(String(text.prefix(sampledCharacters)), with: tagger, into: &kinds)
                    }
                    transcripts += 1
                }
            }
        }

        // Fewer lights can only draw fewer readable words.
        let shownCount = data.totalWords < 60_000 ? 27 : 45
        var found: [YearInReviewData.Item] = []
        for word in counter.words(usedAtLeast: minimumUses) where !YearInReviewCommonWords.all.contains(word.name) {
            guard counter.isJapanese(word.name) || kinds[word.name].map({ $0.meaningful > $0.other }) == true else { continue }
            found.append(word)
            if found.count == shownCount { break }
        }
        // Japanese characters are too detailed to read when small.
        let hasJapanese = found.contains { counter.isJapanese($0.name) }
        return hasJapanese ? Array(found.prefix(18)) : found
    }

    private static func tag(
        _ text: String, with tagger: NLTagger, into kinds: inout [String: (meaningful: Int, other: Int)]
    ) {
        tagger.string = text
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass,
            options: [.omitPunctuation, .omitWhitespace]
        ) { tag, range in
            let written = text[range], word = written.lowercased()
            // Names count as "other", so they never show up.
            switch tag {
            case .noun, .verb, .adjective, .adverb: kinds[word, default: (0, 0)].meaningful += 1
            // Some languages have no word classes, so a capital hints at a name.
            case .other where written.first?.isUppercase == false: kinds[word, default: (0, 0)].meaningful += 1
            default: kinds[word, default: (0, 0)].other += 1
            }
            return true
        }
    }
}

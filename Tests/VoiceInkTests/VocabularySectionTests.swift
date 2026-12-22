import SwiftData
import XCTest
@testable import VoiceInk

private enum DictionarySchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [VocabularyWord.self, WordReplacement.self]
    }

    @Model
    final class VocabularyWord {
        var word: String = ""
        var dateAdded: Date = Date()

        init(word: String, dateAdded: Date = Date()) {
            self.word = word
            self.dateAdded = dateAdded
        }
    }

    @Model
    final class WordReplacement {
        var id: UUID = UUID()
        var originalText: String = ""
        var replacementText: String = ""
        var dateAdded: Date = Date()
        var isEnabled: Bool = true

        init(originalText: String, replacementText: String, dateAdded: Date = Date()) {
            self.originalText = originalText
            self.replacementText = replacementText
            self.dateAdded = dateAdded
        }
    }
}

@MainActor
final class VocabularySectionTests: XCTestCase {
    func testSectionAndWordAssignmentPersist() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("dictionary.store")

        do {
            let configuration = ModelConfiguration(
                "dictionary", schema: schema, url: storeURL, cloudKitDatabase: .none
            )
            let container = try ModelContainer(for: schema, configurations: configuration)
            let writer = ModelContext(container)
            let section = VocabularySection(name: "Tech Stack", sectionDescription: "Use for technologies")
            writer.insert(section)
            writer.insert(VocabularyWord(word: "SwiftData", sectionID: section.id))
            try writer.save()
        }

        let configuration = ModelConfiguration(
            "dictionary", schema: schema, url: storeURL, cloudKitDatabase: .none
        )
        let reopened = try ModelContainer(for: schema, configurations: configuration)
        let reader = ModelContext(reopened)
        let savedSection = try XCTUnwrap(reader.fetch(FetchDescriptor<VocabularySection>()).first)
        let savedWord = try XCTUnwrap(reader.fetch(FetchDescriptor<VocabularyWord>()).first)
        XCTAssertEqual(savedSection.name, "Tech Stack")
        XCTAssertEqual(savedSection.sectionDescription, "Use for technologies")
        XCTAssertEqual(savedWord.sectionID, savedSection.id)
    }

    func testPromptKeepsDescriptionsWithTheirTerms() {
        let section = VocabularySection(name: "Tech Stack", sectionDescription: "Use when discussing technologies")
        let people = VocabularySection(name: "People")
        let words = [
            VocabularyWord(word: "Luis", sectionID: people.id),
            VocabularyWord(word: "WebSocket", sectionID: section.id),
            VocabularyWord(word: "SwiftData", sectionID: section.id),
            VocabularyWord(word: "VoiceInk"),
        ]

        let prompt = CustomVocabularyService.format(words: words, sections: [section, people])

        XCTAssertEqual(
            prompt,
            "Important Vocabulary:\nOther terms: VoiceInk\nPeople: Luis\nTech Stack — Use when discussing technologies: SwiftData, WebSocket"
        )
    }

    func testUnsectionedVocabularyKeepsExistingPromptFormat() {
        let words = [VocabularyWord(word: "VoiceInk"), VocabularyWord(word: "SwiftData")]

        let prompt = CustomVocabularyService.format(words: words, sections: [])

        XCTAssertEqual(prompt, "Important Vocabulary: SwiftData, VoiceInk")
    }

    func testDictionaryArchiveRestoresSectionDescriptionAndAssignment() async throws {
        let schema = Schema([VocabularyWord.self, WordReplacement.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let source = try ModelContainer(for: schema, configurations: configuration)
        let sourceContext = ModelContext(source)
        let section = VocabularySection(name: "Tech Stack", sectionDescription: "Use for technologies")
        sourceContext.insert(section)
        sourceContext.insert(VocabularyWord(word: "SwiftData", sectionID: section.id))
        try sourceContext.save()

        let archive = try DictionaryImportExportService.makeArchive(modelContext: sourceContext)
        let data = try DictionaryImportExportService.encodeArchive(archive)
        let decoded = try DictionaryImportExportService.decodeArchiveData(data).archive
        let destination = try ModelContainer(for: schema, configurations: configuration)
        let destinationContext = ModelContext(destination)

        _ = try await DictionaryImportExportService.apply(
            archive: decoded, mode: .replace, modelContext: destinationContext
        )

        let savedSection = try XCTUnwrap(destinationContext.fetch(FetchDescriptor<VocabularySection>()).first)
        let savedWord = try XCTUnwrap(destinationContext.fetch(FetchDescriptor<VocabularyWord>()).first)
        XCTAssertEqual(savedSection.sectionDescription, "Use for technologies")
        XCTAssertEqual(savedWord.sectionID, savedSection.id)
    }

    func testVersionOneDictionaryArchiveStillDecodes() throws {
        let json = """
            {"format":"voiceink.dictionary","schemaVersion":1,"exportedAt":"2026-01-01T00:00:00Z",\
            "vocabulary":[{"term":"VoiceInk","createdAt":null}],"replacements":[]}
            """

        let archive = try DictionaryImportExportService.decodeArchiveData(Data(json.utf8)).archive

        XCTAssertTrue(archive.sections.isEmpty)
        XCTAssertNil(archive.vocabulary[0].sectionID)
    }

    func testDeletingSectionLeavesItsWordsUnsectioned() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let section = VocabularySection(name: "Tech Stack", sectionDescription: "Use for technologies")
        let duplicate = VocabularyWord(word: "SwiftData")
        let sectionedDuplicate = VocabularyWord(word: "SwiftData", sectionID: section.id)
        let distinctWord = VocabularyWord(word: "WebSocket", sectionID: section.id)
        context.insert(section)
        context.insert(duplicate)
        context.insert(sectionedDuplicate)
        context.insert(distinctWord)
        try context.save()

        let error = VocabularySectionService.delete(
            section,
            words: [duplicate, sectionedDuplicate, distinctWord],
            context: context
        )

        XCTAssertNil(error)
        XCTAssertTrue(try context.fetch(FetchDescriptor<VocabularySection>()).isEmpty)
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        XCTAssertEqual(Set(words.map(\.word)), ["SwiftData", "WebSocket"])
        XCTAssertTrue(words.allSatisfy { $0.sectionID == nil })
    }

    func testVocabularyTermCanRepeatAcrossSectionsButNotWithinOneSection() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let slack = VocabularySection(name: "Slack")
        let people = VocabularySection(name: "People")
        context.insert(slack)
        context.insert(people)
        try context.save()

        XCTAssertNil(DictionaryService.addVocabularyWords(
            "VoiceInk", existing: [], context: context, sectionID: slack.id
        ))
        var words = try context.fetch(FetchDescriptor<VocabularyWord>())
        XCTAssertNil(DictionaryService.addVocabularyWords(
            "voiceink", existing: words, context: context, sectionID: people.id
        ))
        words = try context.fetch(FetchDescriptor<VocabularyWord>())

        XCTAssertNotNil(DictionaryService.addVocabularyWords(
            "VOICEINK", existing: words, context: context, sectionID: slack.id
        ))
        words = try context.fetch(FetchDescriptor<VocabularyWord>())
        XCTAssertEqual(words.count, 2)
        XCTAssertEqual(Set(words.compactMap(\.sectionID)), [slack.id, people.id])
    }

    func testMovingTermDoesNotCreateDuplicateWithinSection() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let slack = VocabularySection(name: "Slack")
        let people = VocabularySection(name: "People")
        let slackWord = VocabularyWord(word: "VoiceInk", sectionID: slack.id)
        let peopleWord = VocabularyWord(word: "voiceink", sectionID: people.id)
        context.insert(slack)
        context.insert(people)
        context.insert(slackWord)
        context.insert(peopleWord)
        try context.save()

        let error = VocabularySectionService.move(peopleWord, to: slack.id, context: context)

        XCTAssertNotNil(error)
        XCTAssertEqual(peopleWord.sectionID, people.id)
        XCTAssertEqual(try context.fetch(FetchDescriptor<VocabularyWord>()).count, 2)

        XCTAssertNil(VocabularySectionService.move(peopleWord, to: nil, context: context))
        XCTAssertNil(peopleWord.sectionID)
        XCTAssertNotNil(VocabularySectionService.move(slackWord, to: nil, context: context))
        XCTAssertEqual(slackWord.sectionID, slack.id)
    }

    func testDictionaryArchivePreservesSameTermInDifferentSections() async throws {
        let schema = Schema([VocabularyWord.self, WordReplacement.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let source = try ModelContainer(for: schema, configurations: configuration)
        let sourceContext = ModelContext(source)
        let slack = VocabularySection(name: "Slack")
        let people = VocabularySection(name: "People")
        sourceContext.insert(slack)
        sourceContext.insert(people)
        sourceContext.insert(VocabularyWord(word: "VoiceInk", sectionID: slack.id))
        sourceContext.insert(VocabularyWord(word: "VoiceInk", sectionID: people.id))
        try sourceContext.save()

        let archive = try DictionaryImportExportService.makeArchive(modelContext: sourceContext)
        let destination = try ModelContainer(for: schema, configurations: configuration)
        let destinationContext = ModelContext(destination)
        _ = try await DictionaryImportExportService.apply(
            archive: archive, mode: .replace, modelContext: destinationContext
        )

        let restoredWords = try destinationContext.fetch(FetchDescriptor<VocabularyWord>())
        XCTAssertEqual(archive.vocabulary.count, 2)
        XCTAssertEqual(restoredWords.count, 2)
        XCTAssertEqual(Set(restoredWords.compactMap(\.sectionID)), [slack.id, people.id])
    }

    func testDictionaryCleanupKeepsSameTermInDifferentSections() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let slack = VocabularySection(name: "Slack")
        let people = VocabularySection(name: "People")
        context.insert(slack)
        context.insert(people)
        context.insert(VocabularyWord(word: "VoiceInk", dateAdded: Date(timeIntervalSince1970: 1), sectionID: slack.id))
        context.insert(VocabularyWord(word: "voiceink", dateAdded: Date(timeIntervalSince1970: 2), sectionID: slack.id))
        context.insert(VocabularyWord(word: "VoiceInk", dateAdded: Date(timeIntervalSince1970: 3), sectionID: people.id))
        try context.save()

        XCTAssertTrue(DictionaryService.cleanUpDictionaryContent(context: context, source: "test"))

        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        XCTAssertEqual(words.count, 2)
        XCTAssertEqual(Set(words.compactMap(\.sectionID)), [slack.id, people.id])
    }

    func testLegacyDictionaryStoreMigratesBeforeDeletingVocabulary() throws {
        let temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let storeURL = temporaryDirectory.appendingPathComponent("dictionary.store")

        do {
            let legacySchema = Schema(versionedSchema: DictionarySchemaV1.self)
            let legacyConfiguration = ModelConfiguration(
                "dictionary", schema: legacySchema, url: storeURL, cloudKitDatabase: .none
            )
            let legacyContainer = try ModelContainer(
                for: legacySchema, configurations: legacyConfiguration
            )
            let legacyContext = ModelContext(legacyContainer)
            legacyContext.insert(DictionarySchemaV1.VocabularyWord(word: "VoiceInk"))
            try legacyContext.save()
        }

        let schema = Schema([VocabularyWord.self, WordReplacement.self, VocabularySection.self])
        let configuration = ModelConfiguration(
            "dictionary", schema: schema, url: storeURL, cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)

        let migratedWord = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularyWord>()).first)
        XCTAssertEqual(migratedWord.word, "VoiceInk")
        XCTAssertNil(migratedWord.sectionID)
        XCTAssertTrue(try context.fetch(FetchDescriptor<VocabularySection>()).isEmpty)
        XCTAssertNil(DictionaryService.removeVocabularyWord(migratedWord, context: context))
        XCTAssertTrue(try context.fetch(FetchDescriptor<VocabularyWord>()).isEmpty)
    }

    func testDevelopmentBuildsUseIsolatedPersistenceDirectories() {
        for identifier in ["com.prakashjoshipax.VoiceInk.nightly", "org.example.VoiceInk"] {
            XCTAssertEqual(
                VoiceInkPersistence.directoryName(bundleIdentifier: identifier, isLocalBuild: false),
                identifier
            )
        }
        for identifier: String? in [nil, ""] {
            XCTAssertEqual(
                VoiceInkPersistence.directoryName(bundleIdentifier: identifier, isLocalBuild: false),
                "com.prakashjoshipax.VoiceInk.unidentified"
            )
        }

        XCTAssertEqual(
            VoiceInkPersistence.directoryName(
                bundleIdentifier: "com.prakashjoshipax.VoiceInk.dev", isLocalBuild: false
            ),
            "com.prakashjoshipax.VoiceInk.dev"
        )
        XCTAssertEqual(
            VoiceInkPersistence.directoryName(
                bundleIdentifier: "com.prakashjoshipax.VoiceInk", isLocalBuild: true
            ),
            "com.prakashjoshipax.VoiceInk.local"
        )
        XCTAssertEqual(
            VoiceInkPersistence.directoryName(
                bundleIdentifier: "com.prakashjoshipax.VoiceInk", isLocalBuild: false
            ),
            "com.prakashjoshipax.VoiceInk"
        )
    }

    func testSavedSectionAndWordsAppearTogetherInEnhancementVocabulary() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)

        XCTAssertNil(VocabularySectionService.save(
            nil,
            name: "Tech Stack",
            description: "Use when discussing technologies",
            existing: [],
            context: context
        ))
        let section = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularySection>()).first)
        XCTAssertNil(DictionaryService.addVocabularyWords(
            "SwiftData, WebSocket", existing: [], context: context, sectionID: section.id
        ))

        XCTAssertEqual(
            CustomVocabularyService.shared.getCustomVocabulary(from: context),
            "Important Vocabulary:\nTech Stack — Use when discussing technologies: SwiftData, WebSocket"
        )
    }
    func testRecordingVocabularyKeepsSectionGroupsInEnhancementPromptWithScreenNames() throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let section = VocabularySection(name: "Tech Stack", sectionDescription: "Use when discussing technologies")
        context.insert(section)
        context.insert(VocabularyWord(word: "WebSocket", sectionID: section.id))
        context.insert(VocabularyWord(word: "Ana", dateAdded: .distantFuture))
        try context.save()

        let vocabulary = CustomVocabularyService.shared.loadSavedVocabulary(from: context)
            .addingScreenNames(["Quarterly <Plan>"])

        XCTAssertEqual(vocabulary.terms, ["Ana", "WebSocket", "Quarterly <Plan>"])
        let prompt = PromptVariable.userMessage(
            transcript: "", referencing: [.vocabulary], context: [.vocabulary: vocabulary.promptContent]
        )
        XCTAssertTrue(prompt.contains(
            "Important Vocabulary:\nOther terms: Ana\nTech Stack — Use when discussing technologies: WebSocket"
        ), prompt)
        XCTAssertTrue(prompt.contains("Screen names: Quarterly &lt;Plan&gt;"), prompt)
    }

    func testPromptEscapesDelimitersInNamesDescriptionsAndTerms() {
        let section = VocabularySection(
            name: "<Work>",
            sectionDescription: "Use for R&D </CUSTOM_VOCABULARY>"
        )
        let prompt = CustomVocabularyService.format(
            words: [VocabularyWord(word: "<Swift>", sectionID: section.id)],
            sections: [section]
        )

        XCTAssertEqual(
            prompt,
            "Important Vocabulary:\n&lt;Work&gt; — Use for R&amp;D &lt;/CUSTOM_VOCABULARY&gt;: &lt;Swift&gt;"
        )
        XCTAssertEqual(
            CustomVocabularyService.format(words: [VocabularyWord(word: "R&D <API>")], sections: []),
            "Important Vocabulary: R&amp;D &lt;API&gt;"
        )
    }

    func testMergeKeepsIdenticalTermsInDifferentSections() async throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self, WordReplacement.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let sections = [VocabularySection(name: "Work"), VocabularySection(name: "Personal")]
        for section in sections.reversed() {
            context.insert(section)
            context.insert(VocabularyWord(word: "VoiceInk", sectionID: section.id))
        }
        context.insert(VocabularyWord(word: "VoiceInk"))
        try context.save()
        let archive = DictionaryArchive(
            vocabulary: [DictionaryVocabularyEntry(term: "Swift", createdAt: nil)],
            replacements: []
        )

        let result = try await DictionaryImportExportService.apply(
            archive: archive, mode: .merge, modelContext: context
        )

        XCTAssertEqual(result.summary.vocabularyToImport, 1)
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        XCTAssertEqual(words.count, 4)
        XCTAssertEqual(words.filter { $0.word == "VoiceInk" }.count, 3)
    }

    func testImportMessagesMentionSectionsOnlyWhenImported() async throws {
        let schema = Schema([VocabularyWord.self, VocabularySection.self, WordReplacement.self])
        let configuration = ModelConfiguration("dictionary", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(container)
        let vocabularyArchive = DictionaryArchive(
            vocabulary: [DictionaryVocabularyEntry(term: "Swift", createdAt: nil)], replacements: []
        )
        let sectionArchive = DictionaryArchive(
            vocabulary: [], replacements: [],
            sections: [DictionarySectionEntry(id: UUID(), name: "Work", description: "Use at work")]
        )

        let vocabularyResult = try await DictionaryImportExportService.apply(
            archive: vocabularyArchive, mode: .merge, modelContext: context
        )
        let sectionResult = try await DictionaryImportExportService.apply(
            archive: sectionArchive, mode: .merge, modelContext: context
        )

        XCTAssertEqual(vocabularyResult.summary.sectionsToImport, 0)
        XCTAssertEqual(vocabularyResult.message.split(separator: "\n").count, 2)
        XCTAssertEqual(sectionResult.summary.sectionsToImport, 1)
        XCTAssertEqual(sectionResult.message.split(separator: "\n").count, 3)
    }

}

import Foundation
import SwiftData
import XCTest

@testable import OKLabsVocabulary

final class LegacyKeytermsImportTests: XCTestCase {
    @MainActor
    func testImportsMissingWordsAndDoesNotRestoreADeletedWord() async throws {
        try withFixture { file, defaults, url in
            let input = "# Project names\nVoiceInk\nAxe-Edit\nAxe-Edit\n Project   Alpha \n"
            try Data(input.utf8).write(to: file)
            let store = try makeStore(url: url)
            let context = store.mainContext
            context.insert(VocabularyWord(word: "voiceink"))
            context.insert(VocabularyWord(word: "Existing"))
            try context.save()

            OKLabsKeytermsFile.importIfNeeded(context: context, defaults: defaults)
            XCTAssertEqual(try words(in: context), ["Axe-Edit", "Existing", "Project Alpha", "voiceink"])
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), input)
            XCTAssertEqual(CustomVocabularyService.shared.loadSavedVocabulary(from: context).savedTerms,
                ["Axe-Edit", "Existing", "Project Alpha", "voiceink"])

            let oldWords = try context.fetch(FetchDescriptor<VocabularyWord>())
            context.delete(try XCTUnwrap(oldWords.first { $0.word == "Axe-Edit" }))
            try context.save()
            try Data((input + "Edit after import\n").utf8).write(to: file)

            let reopenedStore = try makeStore(url: url)
            let reopened = reopenedStore.mainContext
            OKLabsKeytermsFile.importIfNeeded(context: reopened, defaults: defaults)
            XCTAssertEqual(try words(in: reopened), ["Existing", "Project Alpha", "voiceink"])
        }
    }

    @MainActor
    func testUnreadableFileAndTemporaryStorageDoNotConsumeImport() async throws {
        try withFixture { file, defaults, url in
            let store = try makeStore(url: url)
            let context = store.mainContext
            OKLabsKeytermsFile.importIfNeeded(context: context, defaults: defaults)
            XCTAssertTrue(try words(in: context).isEmpty)

            try Data(#"["Name with a comma, Inc.", "Project Beta"]"#.utf8).write(to: file)
            let inMemoryStore = try ModelContainer(for: VocabularyWord.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let inMemory = inMemoryStore.mainContext
            OKLabsKeytermsFile.importIfNeeded(context: inMemory, defaults: defaults)
            XCTAssertTrue(try words(in: inMemory).isEmpty)

            OKLabsKeytermsFile.importIfNeeded(context: context, defaults: defaults)
            XCTAssertEqual(try words(in: context), ["Name with a comma, Inc.", "Project Beta"])
        }
    }

    func testSavedTermsExcludeScreenNamesAndKeepDictionarySpelling() {
        let vocabulary = RecordingVocabulary(savedTerms: ["Project Alpha", "  project    alpha "],
            screenNames: ["PROJECT ALPHA", "Screen Name"])
        XCTAssertEqual(vocabulary.savedTerms, ["Project Alpha"])
        XCTAssertEqual(vocabulary.terms, ["Project Alpha", "Screen Name"])
    }

    @MainActor
    private func withFixture(_ run: (URL, UserDefaults, URL) throws -> Void) throws {
        let id = "LegacyKeytermsImportTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: folder)
        }
        let file = folder.appendingPathComponent("keyterms.txt")
        defaults.set(file.path, forKey: OKLabsSettings.Key.keytermsFile)
        try run(file, defaults, folder.appendingPathComponent("vocabulary.store"))
    }

    @MainActor
    private func makeStore(url: URL) throws -> ModelContainer {
        let schema = Schema([VocabularyWord.self])
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    @MainActor
    private func words(in context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<VocabularyWord>()).map(\.word).sorted()
    }
}

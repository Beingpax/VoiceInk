import Foundation
import SwiftData
import Testing
@testable import VoiceInk

@MainActor
struct TranscriptionDeletionServiceTests {
    private enum ForcedFailure: Error {
        case save
    }

    @Test(arguments: [false, true])
    func removesRecordingAfterDeletionIsSaved(storePlainPath: Bool) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let audioURL = try directory.writeFile("Recordings/recording.wav")
        let (container, transcription) = try makeStore(audioURL: audioURL, storePlainPath: storePlainPath)

        try TranscriptionDeletionService(recordingsDirectory: directory.recordings)
            .delete([transcription], from: container.mainContext)

        #expect(!FileManager.default.fileExists(atPath: audioURL.path))
        #expect(try container.mainContext.fetch(FetchDescriptor<Transcription>()).isEmpty)
    }

    @Test func keepsRecordingWhenSaveFails() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let audioURL = try directory.writeFile("Recordings/recording.wav")
        let (container, transcription) = try makeStore(audioURL: audioURL)
        let service = TranscriptionDeletionService(
            recordingsDirectory: directory.recordings,
            saveChanges: { _ in throw ForcedFailure.save }
        )

        #expect(throws: ForcedFailure.save) {
            try service.delete([transcription], from: container.mainContext)
        }
        #expect(FileManager.default.fileExists(atPath: audioURL.path))
    }

    @Test func keepsFilesOutsideRecordingsDirectory() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let siblingURL = try directory.writeFile("RecordingsBackup/recording.wav")
        let (container, transcription) = try makeStore(audioURL: siblingURL)

        try TranscriptionDeletionService(recordingsDirectory: directory.recordings)
            .delete([transcription], from: container.mainContext)

        #expect(FileManager.default.fileExists(atPath: siblingURL.path))
        #expect(try container.mainContext.fetch(FetchDescriptor<Transcription>()).isEmpty)
    }

    @Test func keepsSymlinkTargetsOutsideRecordingsDirectory() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let externalURL = try directory.writeFile("Documents/original.wav")
        let linkURL = directory.recordings.appendingPathComponent("linked.wav")
        try FileManager.default.createDirectory(at: directory.recordings, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: externalURL)
        let (container, transcription) = try makeStore(audioURL: linkURL)

        try TranscriptionDeletionService(recordingsDirectory: directory.recordings)
            .delete([transcription], from: container.mainContext)

        #expect(FileManager.default.fileExists(atPath: externalURL.path))
    }

    @Test func keepsDirectoriesInsideRecordingsDirectory() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let nestedFileURL = try directory.writeFile("Recordings/Session/recording.wav")
        let (container, transcription) = try makeStore(audioURL: nestedFileURL.deletingLastPathComponent())

        try TranscriptionDeletionService(recordingsDirectory: directory.recordings)
            .delete([transcription], from: container.mainContext)

        #expect(FileManager.default.fileExists(atPath: nestedFileURL.path))
        #expect(try container.mainContext.fetch(FetchDescriptor<Transcription>()).isEmpty)
    }

    private func makeStore(
        audioURL: URL, storePlainPath: Bool = false
    ) throws -> (ModelContainer, Transcription) {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Transcription.self, configurations: configuration)
        let storedURL = storePlainPath ? audioURL.path : audioURL.absoluteString
        let transcription = Transcription(text: "Test", duration: 1, audioFileURL: storedURL)
        container.mainContext.insert(transcription)
        try container.mainContext.save()
        return (container, transcription)
    }
}

private struct TemporaryDirectory {
    let url: URL
    var recordings: URL { url.appendingPathComponent("Recordings", isDirectory: true) }

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptionDeletionServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func writeFile(_ relativePath: String) throws -> URL {
        let fileURL = url.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: fileURL)
        return fileURL
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

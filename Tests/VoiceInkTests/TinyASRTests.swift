import Foundation
import Testing
@testable import VoiceInk

// The test target links the app, whose tinyasr runtime needs downloaded model files; these tests cover the
// pieces that decide what the runtime is given: the gzip installer, language codes, text assembly and the catalog.

struct TinyASRGzipTests {
    private static let plainText = "TinyASR from Telegram\n"
    // `gzip.compress` of `plainText` with mtime=0, then the same with a file name in the header (FNAME).
    private static let archive: [UInt8] = [
        0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x0b, 0xc9, 0xcc, 0xab, 0x74, 0x0c, 0x0e,
        0x52, 0x48, 0x2b, 0xca, 0xcf, 0x55, 0x08, 0x49, 0xcd, 0x49, 0x4d, 0x2f, 0x4a, 0xcc, 0xe5, 0x02, 0x00,
        0x91, 0x22, 0x6e, 0x45, 0x16, 0x00, 0x00, 0x00,
    ]
    private static let archiveWithFileName: [UInt8] = [
        0x1f, 0x8b, 0x08, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x65, 0x6e, 0x2d, 0x72, 0x75, 0x2d, 0x75,
        0x6b, 0x2e, 0x74, 0x7a, 0x66, 0x00, 0x0b, 0xc9, 0xcc, 0xab, 0x74, 0x0c, 0x0e, 0x52, 0x48, 0x2b, 0xca,
        0xcf, 0x55, 0x08, 0x49, 0xcd, 0x49, 0x4d, 0x2f, 0x4a, 0xcc, 0xe5, 0x02, 0x00, 0x91, 0x22, 0x6e, 0x45,
        0x16, 0x00, 0x00, 0x00,
    ]

    @Test func decompressesArchive() throws {
        try withTemporaryDirectory { directory in
            let source = try write(Self.archive, named: "model.tzf.gz", in: directory)
            let destination = directory.appendingPathComponent("model.tzf")
            try GzipDecoder.gunzip(fileAt: source, to: destination)
            #expect(try String(contentsOf: destination, encoding: .utf8) == Self.plainText)
        }
    }

    @Test func skipsFileNameInHeader() throws {
        try withTemporaryDirectory { directory in
            let source = try write(Self.archiveWithFileName, named: "model.tzf.gz", in: directory)
            let destination = directory.appendingPathComponent("model.tzf")
            try GzipDecoder.gunzip(fileAt: source, to: destination)
            #expect(try String(contentsOf: destination, encoding: .utf8) == Self.plainText)
        }
    }

    @Test func rejectsFileThatIsNotGzip() throws {
        try withTemporaryDirectory { directory in
            let source = try write(Array("TZF3 not an archive".utf8), named: "model.tzf.gz", in: directory)
            #expect(throws: GzipDecoder.DecodeError.self) {
                try GzipDecoder.gunzip(fileAt: source, to: directory.appendingPathComponent("model.tzf"))
            }
        }
    }

    @Test func rejectsChecksumMismatch() throws {
        try withTemporaryDirectory { directory in
            var archive = Self.archive
            // The trailer is the CRC-32, then the size; corrupt the first checksum byte.
            archive[archive.count - 8] ^= 0x01
            let source = try write(archive, named: "model.tzf.gz", in: directory)
            #expect(throws: GzipDecoder.DecodeError.checksumMismatch) {
                try GzipDecoder.gunzip(fileAt: source, to: directory.appendingPathComponent("model.tzf"))
            }
        }
    }

    @Test func rejectsTruncatedBody() throws {
        try withTemporaryDirectory { directory in
            // Drop the end of the DEFLATE body but keep the trailer, as a download cut short would not.
            var archive = Self.archive
            archive.removeSubrange(28..<(archive.count - 8))
            let source = try write(archive, named: "model.tzf.gz", in: directory)
            #expect(throws: GzipDecoder.DecodeError.damaged) {
                try GzipDecoder.gunzip(fileAt: source, to: directory.appendingPathComponent("model.tzf"))
            }
        }
    }

    @Test func rejectsSizeMismatch() throws {
        try withTemporaryDirectory { directory in
            var archive = Self.archive
            archive[archive.count - 4] = 0x17
            let source = try write(archive, named: "model.tzf.gz", in: directory)
            #expect(throws: GzipDecoder.DecodeError.sizeMismatch) {
                try GzipDecoder.gunzip(fileAt: source, to: directory.appendingPathComponent("model.tzf"))
            }
        }
    }

    private func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func write(_ bytes: [UInt8], named name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }
}

struct TinyASRLanguageResolutionTests {
    // Codes as the model files name them, each verified against a downloaded pack.
    private let norwegianPack = ["nl", "sv", "no-Bokmål", "no-Nynorsk", "da", "is", "af"]
    private let chinesePack = ["zh-Hans", "zh-Hant"]
    private let uzbekPack = ["en", "uz-Latn", "uz-Latin-Russian", "uz-Cyrl"]
    private let balkanPack = ["bg", "sr", "sr_latn", "hr", "bs", "sl", "mk"]

    @Test func plainCodeResolvesToTheModelsFirstVariant() {
        #expect(TinyASRLanguageResolution.modelCode(for: "uz", in: uzbekPack) == "uz-Latn")
        #expect(TinyASRLanguageResolution.modelCode(for: "no", in: norwegianPack) == "no-Bokmål")
        #expect(TinyASRLanguageResolution.modelCode(for: "sr", in: balkanPack) == "sr")
        #expect(TinyASRLanguageResolution.modelCode(for: "zh", in: chinesePack) == "zh-Hans")
    }

    @Test func matchesIgnoringCaseAndUnderscores() {
        #expect(TinyASRLanguageResolution.modelCode(for: "ZH-hans", in: chinesePack) == "zh-Hans")
        #expect(TinyASRLanguageResolution.modelCode(for: "uz_latn", in: uzbekPack) == "uz-Latn")
        #expect(TinyASRLanguageResolution.modelCode(for: "sr-Latn", in: balkanPack) == "sr_latn")
    }

    @Test func norwegianAliasesReachTheVariants() {
        #expect(TinyASRLanguageResolution.modelCode(for: "nn", in: norwegianPack) == "no-Nynorsk")
        #expect(TinyASRLanguageResolution.modelCode(for: "nb", in: norwegianPack) == "no-Bokmål")
        #expect(TinyASRLanguageResolution.modelCode(for: "nb-NO", in: norwegianPack) == "no-Bokmål")
    }

    @Test func chineseRegionsAndScriptsPickTheirVariant() {
        #expect(TinyASRLanguageResolution.modelCode(for: "zh-CN", in: chinesePack) == "zh-Hans")
        #expect(TinyASRLanguageResolution.modelCode(for: "zh-TW", in: chinesePack) == "zh-Hant")
        #expect(TinyASRLanguageResolution.modelCode(for: "zh-HK", in: chinesePack) == "zh-Hant")
        #expect(TinyASRLanguageResolution.modelCode(for: "zh-Hant", in: chinesePack) == "zh-Hant")
    }

    @Test func languageTheModelLacksIsNil() {
        #expect(TinyASRLanguageResolution.modelCode(for: "de", in: chinesePack) == nil)
        #expect(TinyASRLanguageResolution.modelCode(for: "auto", in: chinesePack) == nil)
        #expect(TinyASRLanguageResolution.modelCode(for: "en", in: []) == nil)
    }
}

struct TinyASRTextTests {
    @Test func wordsJoinWithSpacesUnlessTheScriptJoinsThem() {
        let english = [
            TinyASRWord(text: "VoiceInk", start: 0, end: 0.5, joinsPrevious: false),
            TinyASRWord(text: "turns", start: 0.5, end: 0.8, joinsPrevious: false),
        ]
        #expect(english.joinedText == "VoiceInk turns")

        // Chinese comes out one character per word, each after the first marked as joining.
        let chinese = [
            TinyASRWord(text: "你", start: 0, end: 0.16, joinsPrevious: false),
            TinyASRWord(text: "好，", start: 0.16, end: 0.36, joinsPrevious: true),
            TinyASRWord(text: "这", start: 0.64, end: 0.8, joinsPrevious: true),
        ]
        #expect(chinese.joinedText == "你好，这")
        #expect([TinyASRWord]().joinedText == "")
    }

    @Test func finalTextDropsTheCutoffMarker() {
        #expect(TinyASRTranscriptionService.finalText("Have a great day...") == "Have a great day")
        #expect(TinyASRTranscriptionService.finalText("  Done.  ") == "Done.")
        // The ellipsis is only a marker at the very end.
        #expect(TinyASRTranscriptionService.finalText("Wait... what happened next.") == "Wait... what happened next.")
    }
}

struct TinyASRCatalogTests {
    @Test func everyPackIsRegisteredAsAModel() {
        let registered = TranscriptionModelRegistry.models
        for pack in TinyASRModelCatalog.packs {
            let model = registered.first { $0.name == pack.modelName } as? TinyASRModel
            #expect(model?.pack?.archiveFileName == pack.archiveFileName)
        }
    }

    @Test func modelNamesAreUnique() {
        let names = TinyASRModelCatalog.models.map(\.name)
        #expect(Set(names).count == names.count)
    }

    @Test func everyPackLanguageSurvivesIntoThePicker() {
        for pack in TinyASRModelCatalog.packs {
            let model = TinyASRModelCatalog.model(for: pack)
            // A language missing from LanguageDictionary would be dropped from the picker silently.
            for code in pack.languages {
                #expect(model.supportedLanguages[code] != nil, "\(code) of \(pack.name) is missing a display name")
            }
            let expectsAutoDetect = pack.languages.count > 1
            #expect((model.supportedLanguages["auto"] != nil) == expectsAutoDetect, "\(pack.name) auto-detect mismatch")
            #expect(model.supportedLanguages.count == pack.languages.count + (expectsAutoDetect ? 1 : 0))
            #expect(model.displayName.hasPrefix("TinyASR "))
            #expect(model.provider == .tinyASR)
            #expect(model.supportsStreaming == false)
        }
    }

    @Test func downloadsArePinnedToTheCatalogRevision() {
        let prefix = "https://huggingface.co/\(TinyASRModelCatalog.repository)/resolve/\(TinyASRModelCatalog.revision)/models/"
        for item: any TinyASRDownloadable in TinyASRModelCatalog.packs + TinyASRModelCatalog.sharedAssets {
            #expect(item.downloadURL.absoluteString.hasPrefix(prefix))
            #expect(item.downloadURL.absoluteString.hasSuffix("/" + item.archiveFileName))
            #expect(item.installedFileName == item.archiveFileName.replacingOccurrences(of: ".gz", with: ""))
            #expect(item.expectedFileSize > 0)
            #expect(item.expectedSHA256.count == 64)
        }
    }

    @Test func packLookupUsesTheModelName() {
        #expect(TinyASRModelCatalog.pack(for: "tinyasr-en-ru-uk")?.languages == ["en", "ru", "uk"])
        #expect(TinyASRModelCatalog.pack(for: "en-ru-uk") == nil)
        #expect(TinyASRModelCatalog.pack(for: "ggml-large-v3") == nil)
    }
}

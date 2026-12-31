import Foundation

/// A file TinyASR downloads as gzip and installs unpacked: a language pack, or a file that every pack shares.
protocol TinyASRDownloadable: Sendable {
    /// The file's name on Hugging Face, ending in `.gz`.
    var archiveFileName: String { get }
    var expectedFileSize: Int64 { get }
    var expectedSHA256: String { get }
}

extension TinyASRDownloadable {
    var installedFileName: String {
        String(archiveFileName.dropLast(3))
    }

    var downloadURL: URL {
        URL(
            string:
                "https://huggingface.co/\(TinyASRModelCatalog.repository)/resolve/\(TinyASRModelCatalog.revision)/models/\(archiveFileName)"
        )!
    }

    var installedFileURL: URL {
        TinyASRModelCatalog.installationDirectory.appendingPathComponent(installedFileName, isDirectory: false)
    }

    var checksumFileURL: URL {
        TinyASRModelCatalog.installationDirectory.appendingPathComponent(".\(installedFileName).sha256", isDirectory: false)
    }

    /// True once the unpacked file is in place with the marker written after it, which makes the installation visible.
    var isInstalled: Bool {
        guard let values = try? installedFileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true, values.fileSize ?? 0 > 0
        else { return false }
        let marker = try? String(contentsOf: checksumFileURL, encoding: .utf8)
        return marker == expectedSHA256
    }
}

/// One INT4 Zipformer model file, which tinyasr can recognize in any of its languages.
struct TinyASRLanguagePack: TinyASRDownloadable, Sendable {
    let name: String
    /// The VoiceInk language codes the catalog offers for this pack, each covered by the file.
    let languages: [String]
    let expectedFileSize: Int64
    let expectedSHA256: String

    var archiveFileName: String { "\(name).tzf.gz" }
    var modelName: String { "tinyasr-\(name)" }
}

struct TinyASRSharedAsset: TinyASRDownloadable, Sendable {
    let archiveFileName: String
    let expectedFileSize: Int64
    let expectedSHA256: String
}

enum TinyASRModelCatalog {
    static let repository = "TelegramMessenger/TinyASR"
    /// Model files are versioned together with the library, so both are pinned; the library in scripts/build-tinyasr.sh.
    static let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"
    static let installationDirectory = AppDirectories.downloads.appendingPathComponent("TinyASR", isDirectory: true)

    /// Files every pack needs: the voice activity detector, and the language identifier behind the "auto" setting.
    static let voiceActivityDetection = TinyASRSharedAsset(
        archiveFileName: "silero_vad.onnx.gz",
        expectedFileSize: 1_936_861,
        expectedSHA256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"
    )
    static let languageIdentification = TinyASRSharedAsset(
        archiveFileName: "tinylid.bin.gz",
        expectedFileSize: 3_877_996,
        expectedSHA256: "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876"
    )
    static let sharedAssets = [voiceActivityDetection, languageIdentification]

    /// One pack per language group, as upstream publishes them. Several packs also carry English alongside their
    /// languages; the catalog offers each language through one pack, the one upstream benchmarks it with, so a
    /// language never appears twice in the list.
    static let packs: [TinyASRLanguagePack] = [
        TinyASRLanguagePack(name: "am", languages: ["am"], expectedFileSize: 36_730_123, expectedSHA256: "51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827"),
        TinyASRLanguagePack(name: "ar", languages: ["ar"], expectedFileSize: 31_288_180, expectedSHA256: "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3"),
        TinyASRLanguagePack(name: "be", languages: ["be"], expectedFileSize: 36_771_925, expectedSHA256: "550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744"),
        TinyASRLanguagePack(name: "bg-sr-hr-bs-sl-mk", languages: ["bg", "sr", "hr", "bs", "sl", "mk"], expectedFileSize: 36_792_910, expectedSHA256: "5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189"),
        TinyASRLanguagePack(name: "bn", languages: ["bn"], expectedFileSize: 35_834_382, expectedSHA256: "acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791"),
        TinyASRLanguagePack(name: "el", languages: ["el"], expectedFileSize: 35_845_004, expectedSHA256: "d3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361"),
        TinyASRLanguagePack(name: "en-es-it-pt", languages: ["es", "it", "pt"], expectedFileSize: 32_201_841, expectedSHA256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20"),
        TinyASRLanguagePack(name: "en-km", languages: ["km"], expectedFileSize: 30_127_841, expectedSHA256: "3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590"),
        TinyASRLanguagePack(name: "en-ru-uk", languages: ["en", "ru", "uk"], expectedFileSize: 33_400_935, expectedSHA256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"),
        TinyASRLanguagePack(name: "fa", languages: ["fa"], expectedFileSize: 35_815_690, expectedSHA256: "88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f"),
        TinyASRLanguagePack(name: "fr-de", languages: ["fr", "de"], expectedFileSize: 32_274_593, expectedSHA256: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226"),
        TinyASRLanguagePack(name: "gu-bn-pa-si-or-as", languages: ["gu", "pa", "si", "or", "as"], expectedFileSize: 38_290_793, expectedSHA256: "5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d"),
        TinyASRLanguagePack(name: "he", languages: ["he"], expectedFileSize: 37_799_563, expectedSHA256: "dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365"),
        TinyASRLanguagePack(name: "hi-mr-ur", languages: ["hi", "mr", "ur"], expectedFileSize: 31_845_582, expectedSHA256: "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed"),
        TinyASRLanguagePack(name: "hu-fi-et", languages: ["hu", "fi", "et"], expectedFileSize: 37_774_766, expectedSHA256: "1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353"),
        TinyASRLanguagePack(name: "id-ms", languages: ["id", "ms"], expectedFileSize: 31_307_736, expectedSHA256: "5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac"),
        TinyASRLanguagePack(name: "ja", languages: ["ja"], expectedFileSize: 38_764_152, expectedSHA256: "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7"),
        TinyASRLanguagePack(name: "ka-hy", languages: ["ka", "hy"], expectedFileSize: 36_813_389, expectedSHA256: "28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b"),
        TinyASRLanguagePack(name: "kk-ky", languages: ["kk", "ky"], expectedFileSize: 37_766_858, expectedSHA256: "9af0bc3bb49824d7c5e02a9f81118b19d5d8984af75479a8ab18e8e0ccc7bd12"),
        TinyASRLanguagePack(name: "ko", languages: ["ko"], expectedFileSize: 37_771_646, expectedSHA256: "90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0"),
        TinyASRLanguagePack(name: "ku", languages: ["ku"], expectedFileSize: 36_787_158, expectedSHA256: "142e1985f19571e75761fecd7d40d27d67f6c21090e4245cdebbb28205b08ae8"),
        TinyASRLanguagePack(name: "lt-lv", languages: ["lt", "lv"], expectedFileSize: 36_807_639, expectedSHA256: "908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991"),
        TinyASRLanguagePack(name: "mn", languages: ["mn"], expectedFileSize: 36_715_471, expectedSHA256: "4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295"),
        TinyASRLanguagePack(name: "my", languages: ["my"], expectedFileSize: 35_838_550, expectedSHA256: "d0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce"),
        TinyASRLanguagePack(name: "nl-sv-no-da-is-af", languages: ["nl", "sv", "no", "nn", "da", "is", "af"], expectedFileSize: 38_278_216, expectedSHA256: "f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234"),
        TinyASRLanguagePack(name: "pl-cs-sk", languages: ["pl", "cs", "sk"], expectedFileSize: 31_813_763, expectedSHA256: "66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd"),
        TinyASRLanguagePack(name: "ro-sq", languages: ["ro", "sq"], expectedFileSize: 36_809_390, expectedSHA256: "3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91"),
        TinyASRLanguagePack(name: "ta-te-kn-ml", languages: ["ta", "te", "kn", "ml"], expectedFileSize: 38_749_394, expectedSHA256: "650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853"),
        TinyASRLanguagePack(name: "tg", languages: ["tg"], expectedFileSize: 36_742_394, expectedSHA256: "362f72d70df36b7c7dfeb78b440165d2c3035468dcb39eed0997aa371ebe2f69"),
        TinyASRLanguagePack(name: "th-lo", languages: ["th", "lo"], expectedFileSize: 36_804_870, expectedSHA256: "0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8"),
        TinyASRLanguagePack(name: "tk", languages: ["tk"], expectedFileSize: 36_778_359, expectedSHA256: "17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967"),
        TinyASRLanguagePack(name: "tr-az", languages: ["tr", "az"], expectedFileSize: 31_313_496, expectedSHA256: "8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78"),
        TinyASRLanguagePack(name: "tt-ba", languages: ["tt", "ba"], expectedFileSize: 37_754_681, expectedSHA256: "3417ec872ce7cd9fff0935534a01d788d05b66d5c3e1b6c84f2b46d020442052"),
        TinyASRLanguagePack(name: "uz", languages: ["uz"], expectedFileSize: 34_192_838, expectedSHA256: "28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546"),
        TinyASRLanguagePack(name: "vi", languages: ["vi"], expectedFileSize: 36_794_068, expectedSHA256: "57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe"),
        TinyASRLanguagePack(name: "yue", languages: ["yue"], expectedFileSize: 39_728_127, expectedSHA256: "8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e"),
        TinyASRLanguagePack(name: "zh", languages: ["zh-Hans", "zh-Hant"], expectedFileSize: 37_248_428, expectedSHA256: "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59"),
    ]

    private static let packsByModelName = Dictionary(uniqueKeysWithValues: packs.map { ($0.modelName, $0) })

    static func pack(for modelName: String) -> TinyASRLanguagePack? {
        packsByModelName[modelName]
    }

    static var models: [TinyASRModel] {
        packs.map(model(for:))
    }

    static func model(for pack: TinyASRLanguagePack) -> TinyASRModel {
        let languageNames = listNames(pack.languages)
        return TinyASRModel(
            name: pack.modelName,
            displayName: "TinyASR \(languageNames)",
            description: String(
                localized: "Telegram's tiny on-device model for \(languageNames). Download size \(downloadSizeLabel(pack.expectedFileSize))"
            ),
            size: downloadSizeLabel(pack.expectedFileSize),
            speed: 0.99,
            accuracy: 0.9,
            ramUsage: 0.12,
            supportedLanguages: LanguageDictionary.forCodes(
                pack.languages, includesAutoDetect: pack.languages.count > 1)
        )
    }

    /// The language names as a list, short enough for a model's title.
    private static func listNames(_ codes: [String]) -> String {
        // Scripts of one language, such as Chinese, read as one name.
        var names: [String] = []
        for code in codes {
            let name = languageName(code)
            if !names.contains(name) { names.append(name) }
        }
        if names.count > 4 {
            return names.prefix(3).joined(separator: ", ") + String(localized: " +\(names.count - 3) more")
        }
        guard let last = names.last else { return "" }
        return (names.dropLast().joined(separator: ", ") + (names.count > 1 ? " & " : "")) + last
    }

    private static func languageName(_ code: String) -> String {
        (LanguageDictionary.all[code] ?? code).replacingOccurrences(of: #" \([^)]*\)$"#, with: "", options: .regularExpression)
    }

    private static func downloadSizeLabel(_ byteCount: Int64) -> String {
        "\(Int((Double(byteCount) / 1_000_000).rounded())) MB"
    }
}

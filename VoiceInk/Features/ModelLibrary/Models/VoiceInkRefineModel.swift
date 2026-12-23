import Foundation

/// The VoiceInk Refine models, in the order the catalog lists them.
enum VoiceInkRefineModel: String, CaseIterable, Identifiable, Sendable {
    case mini = "VoiceInk Refine Mini"
    case v1 = "VoiceInk Refine V1"

    typealias ModelFile = VoiceInkRefineModelDownloader.ModelFile

    var id: String { rawValue }

    var displayName: String { rawValue }

    /// Mini is the default; V1 gives the best quality on Macs with 16 GB or more.
    var isRecommended: Bool { self == .mini }

    var repositoryID: String {
        switch self {
        case .mini: return "beingpax/VoiceInk-Refine-Mini"
        case .v1: return "beingpax/VoiceInk-Refine-V1"
        }
    }

    var revision: String {
        switch self {
        case .mini: return "6e32a47630f8dd7639abd72388baff53ff050abd"
        case .v1: return "ba1845c951c58d9951c8b970a81a6046c11f20a2"
        }
    }

    /// V1 keeps its original folder so existing downloads stay valid.
    var folderName: String {
        switch self {
        case .mini: return "VoiceInkRefineMini"
        case .v1: return "VoiceInkRefine"
        }
    }

    var languageCodes: [String] {
        switch self {
        case .mini, .v1: return ["en", "fr", "de", "es", "pl"]
        }
    }

    /// Peak memory measured while cleaning up a 220-word transcript on Apple silicon.
    var peakMemoryGB: Double {
        switch self {
        case .mini: return 0.8
        case .v1: return 1.5
        }
    }

    var minimumMemoryGB: Int {
        switch self {
        case .mini: return 8
        case .v1: return 16
        }
    }

    var systemPrompt: String {
        switch self {
        case .mini:
            return """
                Clean up this speech transcript: remove fillers and repetitions, apply spoken corrections and formatting. Return only the cleaned text in the same language.
                """
        case .v1:
            return """
                Transform raw ASR input into polished text. Preserve the original meaning and tone. Handle punctuation, capitalization, and spoken formatting cues properly. Remove fillers, repetitions, false starts, and discarded self-corrections. Output only the final text.
                """
        }
    }

    var totalBytes: Int64 {
        VoiceInkRefineModelDownloader.totalBytes(of: files)
    }

    var files: [ModelFile] {
        switch self {
        case .mini: return Self.miniFiles
        case .v1: return Self.v1Files
        }
    }

    var upgradeBenefit: String {
        String(localized: "Better transcription cleanup")
    }

    /// The previous release; an install of it stays usable until it's upgraded.
    var previousFiles: [ModelFile]? {
        switch self {
        case .mini: return Self.miniBuild1201Files
        case .v1: return Self.v1EnglishFiles
        }
    }

    // Build 1218 (revision 6e32a47).
    private static let miniFiles: [ModelFile] = [
        ModelFile(
            path: "LICENSE",
            size: 11_544,
            sha256: "bbedc3fda3305820b977265f01b8619d87570a6739de3a5582c3464840f1e57a"
        ),
        ModelFile(
            path: "README.md",
            size: 4_033,
            sha256: "13ede68a2b0dac17c85927dd073ff002a53c91b4ba424c6c2a3be1660b085aa8"
        ),
        ModelFile(
            path: "chat_template.jinja",
            size: 7_755,
            sha256: "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80"
        ),
        ModelFile(
            path: "config.json",
            size: 2_625,
            sha256: "919d818806acc6093475afcccc40b4c27deb509ef1508ba940c71c9b3ce83ab5"
        ),
        ModelFile(
            path: "model.safetensors",
            size: 424_027_104,
            sha256: "4a3f6b886f942aa9c7a01ee2e85df8ea311e6a70e6e4d515592d631feae99262"
        ),
        ModelFile(
            path: "model.safetensors.index.json",
            size: 60_784,
            sha256: "d95a2e17af08ab870498266088eccee4d0a012338c604465ae7df24b976c488e"
        ),
        ModelFile(
            path: "tokenizer.json",
            size: 19_989_343,
            sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"
        ),
        ModelFile(
            path: "tokenizer_config.json",
            size: 1_176,
            sha256: "253684edcbcae5b893442b7de203b7d48230f6eea05de71f2d8e1a0575007528"
        ),
    ]

    // Build 1201 (revision 22e0136), downloaded from its 4-bit folder into a flat local folder.
    private static let miniBuild1201Files: [ModelFile] = [
        ModelFile(
            path: "LICENSE",
            size: 11_544,
            sha256: "bbedc3fda3305820b977265f01b8619d87570a6739de3a5582c3464840f1e57a"
        ),
        ModelFile(
            path: "README.md",
            size: 4_072,
            sha256: "8eb48f355503ac1c000d0a00951331c256a28cc68df197066aec0c7a938b5ce3"
        ),
        ModelFile(
            path: "chat_template.jinja",
            remotePath: "4bit/chat_template.jinja",
            size: 7_755,
            sha256: "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80"
        ),
        ModelFile(
            path: "config.json",
            remotePath: "4bit/config.json",
            size: 2_625,
            sha256: "919d818806acc6093475afcccc40b4c27deb509ef1508ba940c71c9b3ce83ab5"
        ),
        ModelFile(
            path: "model.safetensors",
            remotePath: "4bit/model.safetensors",
            size: 424_027_104,
            sha256: "9d7f4a477cc625c02fb3f4308207e72064c8463014e9aaf749889f1ff080abb8"
        ),
        ModelFile(
            path: "model.safetensors.index.json",
            remotePath: "4bit/model.safetensors.index.json",
            size: 60_784,
            sha256: "d95a2e17af08ab870498266088eccee4d0a012338c604465ae7df24b976c488e"
        ),
        ModelFile(
            path: "tokenizer.json",
            remotePath: "4bit/tokenizer.json",
            size: 19_989_343,
            sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"
        ),
        ModelFile(
            path: "tokenizer_config.json",
            remotePath: "4bit/tokenizer_config.json",
            size: 1_176,
            sha256: "253684edcbcae5b893442b7de203b7d48230f6eea05de71f2d8e1a0575007528"
        ),
    ]

    // Build 1218 (revision ba1845c).
    private static let v1Files: [ModelFile] = [
        ModelFile(
            path: ".gitattributes",
            size: 1_570,
            sha256: "34448b82c17d60fec9b65b1f093c115ddbaadc04beb1b0140b6bfed2e012a930"
        ),
        ModelFile(
            path: "LICENSE-QWEN-APACHE-2.0.txt",
            size: 11_544,
            sha256: "bbedc3fda3305820b977265f01b8619d87570a6739de3a5582c3464840f1e57a"
        ),
        ModelFile(
            path: "LICENSE.md",
            size: 275,
            sha256: "ab9ec0078c932a50c5dc077d58fd1b77aa1f8ad395cc93c314cce84fa5263e11"
        ),
        ModelFile(
            path: "README.md",
            size: 1_089,
            sha256: "b090fab20128f4d3728432489c584f59e73ac7ace663e3b0155bc2aecaaf703c"
        ),
        ModelFile(
            path: "THIRD_PARTY_NOTICES.md",
            size: 479,
            sha256: "bb910585f2eab7e4fdc42b434f50d3c27fd29737ce32644ee2c0c26981015c19"
        ),
        ModelFile(
            path: "chat_template.jinja",
            size: 7_755,
            sha256: "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80"
        ),
        ModelFile(
            path: "config.json",
            size: 2_625,
            sha256: "8893a91e9b7763d7b94c6db181f5b7c79c6f4881a69cefb11549eefcab1823bf"
        ),
        ModelFile(
            path: "model.safetensors",
            size: 1_059_404_983,
            sha256: "d26075da92c6f75ce4139ed0f0ea2a3734c3109d605dc0449bb5b63d1b1d99f0"
        ),
        ModelFile(
            path: "model.safetensors.index.json",
            size: 60_786,
            sha256: "3b2dffa510d1d73decdbc12d5e1bc7d6a9f7b2deb631bfd84238a1f8fc4e0fd1"
        ),
        ModelFile(
            path: "tokenizer.json",
            size: 19_989_343,
            sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"
        ),
        ModelFile(
            path: "tokenizer_config.json",
            size: 1_176,
            sha256: "253684edcbcae5b893442b7de203b7d48230f6eea05de71f2d8e1a0575007528"
        ),
    ]

    // The English-only release (revision ad66541).
    private static let v1EnglishFiles: [ModelFile] = [
        ModelFile(
            path: ".gitattributes",
            size: 1_570,
            sha256: "34448b82c17d60fec9b65b1f093c115ddbaadc04beb1b0140b6bfed2e012a930"
        ),
        ModelFile(
            path: "LICENSE-QWEN-APACHE-2.0.txt",
            size: 11_544,
            sha256: "bbedc3fda3305820b977265f01b8619d87570a6739de3a5582c3464840f1e57a"
        ),
        ModelFile(
            path: "LICENSE.md",
            size: 275,
            sha256: "ab9ec0078c932a50c5dc077d58fd1b77aa1f8ad395cc93c314cce84fa5263e11"
        ),
        ModelFile(
            path: "README.md",
            size: 965,
            sha256: "c4fd4a4e32552136f44dbd9526ee6ba97e02078ba520e89ab0e68de518642a0b"
        ),
        ModelFile(
            path: "THIRD_PARTY_NOTICES.md",
            size: 479,
            sha256: "bb910585f2eab7e4fdc42b434f50d3c27fd29737ce32644ee2c0c26981015c19"
        ),
        ModelFile(
            path: "chat_template.jinja",
            size: 6_412,
            sha256: "83b19588ce0999213e4a36b855e104d3937c6271bb5711400dd399407233a3d4"
        ),
        ModelFile(
            path: "config.json",
            size: 2_479,
            sha256: "257f7f080bde674382cb09df314bf4f2b5d4f5c6b6465d3a8d6c98d8443b5b12"
        ),
        ModelFile(
            path: "model.safetensors",
            size: 1_059_404_951,
            sha256: "3cdfe2f506f71f2c5d5af23aa8fe3572989d2f364a7317322220621a86aaf5f6"
        ),
        ModelFile(
            path: "model.safetensors.index.json",
            size: 60_786,
            sha256: "3b2dffa510d1d73decdbc12d5e1bc7d6a9f7b2deb631bfd84238a1f8fc4e0fd1"
        ),
        ModelFile(
            path: "tokenizer.json",
            size: 19_989_325,
            sha256: "06b9509352d2af50381ab2247e083b80d32d5c0aba91c272ca9ff729b6a0e523"
        ),
        ModelFile(
            path: "tokenizer_config.json",
            size: 582,
            sha256: "f7c2417da2c86b4fa75c6bbabc8be6cbc8de0ec971bd153f49fd1d0907ed2b1e"
        ),
    ]
}

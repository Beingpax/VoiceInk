import Foundation

struct TranscribeCppModelArtifact: Sendable {
    let modelName: String
    let fileName: String
    let repository: String
    let repositoryRevision: String
    let expectedFileSize: Int64
    let expectedSHA256: String
    let architectureHint: String?
    let enablesInverseTextNormalization: Bool
    let maximumChunkSeconds: Int
    let boundarySearchSeconds: Int
    let boundaryEnergyWindowSamples: Int
    // Seconds between live word-agreement passes; nil means no live streaming.
    var streamingIntervalSeconds: Double? = nil

    var downloadURL: URL {
        URL(
            string: "https://huggingface.co/\(repository)/resolve/\(repositoryRevision)/\(fileName)"
        )!
    }

    var modelDirectory: URL {
        Self.applicationSupportDirectory
            .appendingPathComponent("TranscribeCpp", isDirectory: true)
            .appendingPathComponent(modelName, isDirectory: true)
    }

    var modelFileURL: URL {
        modelDirectory.appendingPathComponent(fileName, isDirectory: false)
    }

    var checksumFileURL: URL {
        modelDirectory.appendingPathComponent(".\(fileName).sha256", isDirectory: false)
    }

    var installedModelFileURL: URL? {
        modelFileIsValid(in: modelDirectory) ? modelFileURL : nil
    }

    func modelFileIsValid(in directory: URL) -> Bool {
        let fileURL = directory.appendingPathComponent(fileName, isDirectory: false)
        let checksumURL = directory.appendingPathComponent(".\(fileName).sha256", isDirectory: false)

        guard
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true,
            let size = values.fileSize,
            Int64(size) == expectedFileSize
        else {
            return false
        }

        let installedChecksum = try? String(contentsOf: checksumURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return installedChecksum == expectedSHA256
    }

    func removeInstalledFiles() {
        try? FileManager.default.removeItem(at: modelDirectory)
    }

    private static var applicationSupportDirectory: URL {
        AppDirectories.downloads
    }
}

enum TranscribeCppModelCatalog {
    static let cohereTranscribe = TranscribeCppModelArtifact(
        modelName: "cohere-transcribe",
        fileName: "cohere-transcribe-03-2026-Q4_K_M.gguf",
        repository: "handy-computer/cohere-transcribe-03-2026-gguf",
        repositoryRevision: "dfa4adebb64f3076b7b6b90b721275cc069cb421",
        expectedFileSize: 1_558_162_944,
        expectedSHA256: "0ea56826d8bd5d74b7143a4a04e022dc1bb75452cfae49d98b6acb0c1d16a1fb",
        architectureHint: "cohere",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 35,
        boundarySearchSeconds: 5,
        boundaryEnergyWindowSamples: 1_600
    )

    static let cohereTranscribe2Nano = TranscribeCppModelArtifact(
        modelName: "cohere-transcribe-2.0-nano",
        fileName: "cohere-transcribe-2.0-nano-Q4_K_M.gguf",
        repository: "handy-computer/cohere-transcribe-2.0-nano-gguf",
        repositoryRevision: "e964315c3683c5c767418452ccce0819f455ac11",
        expectedFileSize: 334_728_224,
        expectedSHA256: "96685bb54510d43e6cd7c729d02931a232466721cc4de3cec5d5d4f3438bcf81",
        architectureHint: "cohere_v2",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 35,
        boundarySearchSeconds: 5,
        boundaryEnergyWindowSamples: 1_600,
        streamingIntervalSeconds: 1.0
    )

    static let cohereTranscribe2 = TranscribeCppModelArtifact(
        modelName: "cohere-transcribe-2.0",
        fileName: "cohere-transcribe-2.0-Q4_K_M.gguf",
        repository: "handy-computer/cohere-transcribe-2.0-gguf",
        repositoryRevision: "c5ee570b152bafdede71a08da15a10526d889209",
        expectedFileSize: 1_404_711_296,
        expectedSHA256: "27ce7f9d9a69bf00353e8d69a17a4a79f070fad993a3e836ab76514589da8890",
        architectureHint: "cohere_v2",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 35,
        boundarySearchSeconds: 5,
        boundaryEnergyWindowSamples: 1_600,
        streamingIntervalSeconds: 1.5
    )

    static let gigaAMMultilingual = TranscribeCppModelArtifact(
        modelName: "gigaam-multilingual-v2",
        fileName: "gigaam-multilingual-v2-e2e-rnnt-Q4_K_M.gguf",
        repository: "handy-computer/gigaam-multilingual-v2-e2e-rnnt-gguf",
        repositoryRevision: "900498822f139362454a97a487a9e9778ca57b01",
        expectedFileSize: 465_101_952,
        expectedSHA256: "787de12c943d14c947376447260da75272e92a1ff3eb981203b3985fb82379b6",
        architectureHint: "gigaam",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 25,
        boundarySearchSeconds: 3,
        boundaryEnergyWindowSamples: 1_600
    )

    static let graniteSpeech5 = TranscribeCppModelArtifact(
        modelName: "granite-speech-5.0-turboctc",
        fileName: "granite-speech-5.0-470m-turboctc-Q4_K_M.gguf",
        repository: "handy-computer/granite-speech-5.0-470m-turboctc-gguf",
        repositoryRevision: "0cf5be9f4bcd479989e6a24d142094d34d552daa",
        expectedFileSize: 279_114_080,
        expectedSHA256: "3f30525381d72246b7f99e49b6cb66b249cf1b990c6c3d0e031a7765735f513e",
        architectureHint: "granite5_ctc",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 30,
        boundarySearchSeconds: 3,
        boundaryEnergyWindowSamples: 1_600
    )

    static let senseVoiceSmall = TranscribeCppModelArtifact(
        modelName: "sensevoice-small",
        fileName: "SenseVoiceSmall-Q8_0.gguf",
        repository: "handy-computer/SenseVoiceSmall-gguf",
        repositoryRevision: "4a08b8e900b38a977e32eb08d5d0697d6e72ba04",
        expectedFileSize: 252_684_608,
        expectedSHA256: "6c759ee4c9748c9b3f7a5a60ca74f0f7e685fb9d45d1378fce7cfd62f59adf29",
        architectureHint: "sensevoice",
        enablesInverseTextNormalization: true,
        maximumChunkSeconds: 30,
        boundarySearchSeconds: 3,
        boundaryEnergyWindowSamples: 1_600
    )

    static let qwen3ASR06B = TranscribeCppModelArtifact(
        modelName: "qwen3-asr-0.6b",
        fileName: "Qwen3-ASR-0.6B-Q4_K_M.gguf",
        repository: "handy-computer/Qwen3-ASR-0.6B-gguf",
        repositoryRevision: "7e7c69a577fa2725dfedbe34b5e999336e30a19b",
        expectedFileSize: 589_560_480,
        expectedSHA256: "5b58f32a58ffa2c8783e0b0963485623e286e6272d953dfc9e28bc3447dee0c0",
        architectureHint: "qwen3_asr",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 30,
        boundarySearchSeconds: 3,
        boundaryEnergyWindowSamples: 1_600
    )

    static let qwen3ASR17B = TranscribeCppModelArtifact(
        modelName: "qwen3-asr-1.7b",
        fileName: "Qwen3-ASR-1.7B-Q4_K_M.gguf",
        repository: "handy-computer/Qwen3-ASR-1.7B-gguf",
        repositoryRevision: "0e0a596e3959c3f3f2ab7d443a5b6f0f4a4bba6f",
        expectedFileSize: 1_319_830_496,
        expectedSHA256: "b7afe3674f653fa84f712ed2440353c6e7cf7f93697fef76b05a26538b24844e",
        architectureHint: "qwen3_asr",
        enablesInverseTextNormalization: false,
        maximumChunkSeconds: 30,
        boundarySearchSeconds: 3,
        boundaryEnergyWindowSamples: 1_600
    )

    private static let artifactsByModelName = [
        cohereTranscribe.modelName: cohereTranscribe,
        cohereTranscribe2Nano.modelName: cohereTranscribe2Nano,
        cohereTranscribe2.modelName: cohereTranscribe2,
        gigaAMMultilingual.modelName: gigaAMMultilingual,
        graniteSpeech5.modelName: graniteSpeech5,
        senseVoiceSmall.modelName: senseVoiceSmall,
        qwen3ASR06B.modelName: qwen3ASR06B,
        qwen3ASR17B.modelName: qwen3ASR17B,
    ]

    static func artifact(for modelName: String) -> TranscribeCppModelArtifact? {
        artifactsByModelName[modelName]
    }
}

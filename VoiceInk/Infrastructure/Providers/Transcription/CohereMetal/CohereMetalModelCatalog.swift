import CryptoKit
import Foundation
import Metal

/// One file of a Cohere Metal bundle, pinned by size and SHA-256.
struct CohereMetalFile: Sendable {
    let name: String
    let size: Int64
    let sha256: String
}

/// The GPU (cohere-metal) build of a Cohere Transcribe model, hosted on Hugging Face at a pinned revision.
struct CohereMetalBundle: Sendable {
    static let repository = "beingpax/VoiceInk-Cohere-Metal"
    static let revision = "b2683966faa5c5dccb0b57a7e222ab07221d657d"

    let modelName: String
    let folder: String
    let files: [CohereMetalFile]
    // Seconds between live word-agreement passes on the GPU engine.
    let streamingIntervalSeconds: Double

    // Where bundles install; tests point it elsewhere.
    var root = AppDirectories.downloads.appendingPathComponent("CohereMetal", isDirectory: true)

    var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }

    var directory: URL { root.appendingPathComponent(folder, isDirectory: true) }

    var stagingDirectory: URL {
        directory.deletingLastPathComponent().appendingPathComponent("\(folder)-download", isDirectory: true)
    }

    // Written last, so a folder without it is an unfinished install.
    var markerURL: URL { directory.appendingPathComponent(".verified", isDirectory: false) }

    func downloadURL(for file: CohereMetalFile) -> URL {
        URL(string: "https://huggingface.co/\(Self.repository)/resolve/\(Self.revision)/\(folder)/\(file.name)")!
    }

    var isInstalled: Bool {
        guard (try? String(contentsOf: markerURL, encoding: .utf8)) == markerContents else { return false }
        return files.allSatisfy { file in
            let values = try? directory.appendingPathComponent(file.name).resourceValues(forKeys: [.fileSizeKey])
            return values?.fileSize.map(Int64.init) == file.size
        }
    }

    var markerContents: String { files.map(\.sha256).joined(separator: "\n") }

    func removeInstalledFiles() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: stagingDirectory)
    }
}

enum CohereMetalModelCatalog {
    static let cohereTranscribe2Nano = CohereMetalBundle(
        modelName: "cohere-transcribe-2.0-nano",
        folder: "cohere-transcribe-2.0-nano-q8",
        files: [
            CohereMetalFile(name: "weights.bin", size: 513_458_176, sha256: "0d252be1eeaaeaea032457023511e88ed053184cd8dd44a7c508f72a9303a018"),
            CohereMetalFile(name: "index.json", size: 93_315, sha256: "8e1d0435940eb341ffbee1223a3077fb8ca629cea8eac765e3b391b4c1a085c3"),
            CohereMetalFile(name: "vocab.json", size: 170_589, sha256: "71fdbd5e26b07d5310d59ab46e3dda6e2bc9f143e9ed21a4c47b14ab1604517e"),
            CohereMetalFile(name: "alignment.json", size: 599_106, sha256: "8d9588869cf05c4244e33fd797fafb38677d30ff9fc18f27f50a805d228551f3"),
        ],
        streamingIntervalSeconds: 0.5
    )

    static let cohereTranscribe2 = CohereMetalBundle(
        modelName: "cohere-transcribe-2.0",
        folder: "cohere-transcribe-2.0-q4b16",
        files: [
            CohereMetalFile(name: "weights.bin", size: 1_382_776_832, sha256: "3c65da5b0a6af55db23c1adbdf255b060f551d3e15dc2416e0ef4e466e793e7c"),
            CohereMetalFile(name: "index.json", size: 224_943, sha256: "b660c0480d291085343603251a7ce7c584dac30c9cba22b1f65d71e49a74e3cb"),
            CohereMetalFile(name: "vocab.json", size: 170_589, sha256: "71fdbd5e26b07d5310d59ab46e3dda6e2bc9f143e9ed21a4c47b14ab1604517e"),
            CohereMetalFile(name: "alignment.json", size: 599_106, sha256: "8d9588869cf05c4244e33fd797fafb38677d30ff9fc18f27f50a805d228551f3"),
        ],
        streamingIntervalSeconds: 0.75
    )

    private static let bundlesByModelName = Dictionary(
        uniqueKeysWithValues: [cohereTranscribe2Nano, cohereTranscribe2].map { ($0.modelName, $0) }
    )

    static func bundle(for modelName: String) -> CohereMetalBundle? {
        bundlesByModelName[modelName]
    }

    /// Times faster than real time on an M2 Pro, measured on 500 LibriSpeech clips with the builds VoiceInk ships.
    static func measuredSpeed(for modelName: String) -> (gpu: Int, standard: Int)? {
        switch modelName {
        case cohereTranscribe2Nano.modelName: (gpu: 137, standard: 91)
        case cohereTranscribe2.modelName: (gpu: 39, standard: 33)
        default: nil
        }
    }
}

/// The engines a Cohere model can run on.
enum CohereEngine: String, CaseIterable, Identifiable {
    case gpu
    case standard

    var id: String { rawValue }
}

/// Whether this Mac runs the GPU engine (Apple Silicon, Metal 4, macOS 26+), and which engine each Cohere model uses.
enum CohereMetalSupport {
    private static let failedOSKey = "CohereMetalFailedOnOSVersion"
    private static let failureCountKey = "CohereMetalConsecutiveFailures"
    // A single GPU error can be transient; this many in a row turn the engine off.
    private static let failuresBeforeDisabling = 2

    static let isHardwareSupported: Bool = {
        #if arch(arm64)
        guard #available(macOS 26, *), let device = MTLCreateSystemDefaultDevice() else { return false }
        return device.supportsFamily(.metal4) && device.supportsFamily(.apple7)
        #else
        return false
        #endif
    }()

    private static var osVersion: String { ProcessInfo.processInfo.operatingSystemVersionString }

    /// Off after the engine failed on this macOS version; an OS update tries again.
    static var isAvailable: Bool {
        isHardwareSupported && UserDefaults.standard.string(forKey: failedOSKey) != osVersion
    }

    static func markFailed() {
        UserDefaults.standard.set(osVersion, forKey: failedOSKey)
        UserDefaults.standard.removeObject(forKey: failureCountKey)
    }

    /// Counts a runtime failure; returns true once the engine has been turned off for this macOS version.
    static func recordFailure() -> Bool {
        let count = UserDefaults.standard.integer(forKey: failureCountKey) + 1
        guard count >= failuresBeforeDisabling else {
            UserDefaults.standard.set(count, forKey: failureCountKey)
            return false
        }
        markFailed()
        return true
    }

    static func recordSuccess() {
        if UserDefaults.standard.object(forKey: failureCountKey) != nil {
            UserDefaults.standard.removeObject(forKey: failureCountKey)
        }
    }

    static func bundle(for modelName: String) -> CohereMetalBundle? {
        isAvailable ? CohereMetalModelCatalog.bundle(for: modelName) : nil
    }

    /// The installed GPU bundle, whether or not it's the engine in use.
    static func installedBundle(for modelName: String) -> CohereMetalBundle? {
        guard let bundle = bundle(for: modelName), bundle.isInstalled else { return nil }
        return bundle
    }

    // MARK: - Engine choice

    private static func engineKey(_ modelName: String) -> String { "CohereEngine.\(modelName)" }

    /// The picked engine, else the installed one, else the GPU for a fresh download.
    static func preferredEngine(for modelName: String) -> CohereEngine {
        resolveEngine(
            stored: UserDefaults.standard.string(forKey: engineKey(modelName)).flatMap(CohereEngine.init(rawValue:)),
            gpuSupported: bundle(for: modelName) != nil,
            gpuInstalled: installedBundle(for: modelName) != nil,
            standardInstalled: hasStandardFiles(modelName)
        )
    }

    static func resolveEngine(stored: CohereEngine?, gpuSupported: Bool, gpuInstalled: Bool, standardInstalled: Bool) -> CohereEngine {
        guard gpuSupported else { return .standard }
        if let stored { return stored }
        if gpuInstalled { return .gpu }
        return standardInstalled ? .standard : .gpu
    }

    /// Whether someone picked an engine in the Engine menu.
    static func hasChosenEngine(for modelName: String) -> Bool {
        UserDefaults.standard.string(forKey: engineKey(modelName)) != nil
    }

    /// nil clears the choice, so the engine follows the files on disk again.
    static func setPreferredEngine(_ engine: CohereEngine?, for modelName: String) {
        UserDefaults.standard.set(engine?.rawValue, forKey: engineKey(modelName))
    }

    static func hasStandardFiles(_ modelName: String) -> Bool {
        TranscribeCppModelCatalog.artifact(for: modelName)?.installedModelFileURL != nil
    }

    /// Whether the files of the engine in use are on disk.
    static func hasPreferredEngineFiles(_ modelName: String) -> Bool {
        preferredEngine(for: modelName) == .gpu ? installedBundle(for: modelName) != nil : hasStandardFiles(modelName)
    }

    /// The GPU bundle transcription runs on, when it's installed and in use.
    static func activeBundle(for modelName: String) -> CohereMetalBundle? {
        guard let bundle = installedBundle(for: modelName), preferredEngine(for: modelName) == .gpu else { return nil }
        return bundle
    }

    nonisolated static func sha256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 8 * 1_024 * 1_024), !data.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

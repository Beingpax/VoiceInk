import AppKit
import CryptoKit
import Foundation
import os

enum TinyASRInstallError: LocalizedError {
    case checksumMismatch(String)

    var errorDescription: String? {
        switch self {
        case .checksumMismatch(let file):
            return "The downloaded \(file) is damaged."
        }
    }
}

@MainActor
final class TinyASRModelManager: ObservableObject {
    static let shared = TinyASRModelManager()
    private static let maximumDownloadAttempts = 3

    @Published private var downloadStatuses: [String: TranscribeCppDownloadStatus] = [:]

    var onModelDeleted: ((String) -> Void)?
    var onModelsChanged: (() -> Void)?

    private var activeDownloadTasks: [String: Task<Void, Never>] = [:]
    /// The one download of the VAD and language identifier that concurrent pack downloads share.
    private var sharedAssetsTask: Task<Void, Error>?
    // Cached so list redraws don't hit the disk for every model.
    private var installedStates: [String: Bool] = [:]
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TinyASRModelManager")

    private init() {}

    func isModelDownloaded(_ model: TinyASRModel) -> Bool {
        isModelDownloaded(named: model.name)
    }

    func isModelDownloaded(named modelName: String) -> Bool {
        if let cached = installedStates[modelName] { return cached }
        let isInstalled = TinyASRModelCatalog.pack(for: modelName)?.isInstalled ?? false
        installedStates[modelName] = isInstalled
        return isInstalled
    }

    /// True from when a download starts until it ends, even before its first progress.
    func isModelDownloading(_ model: TinyASRModel) -> Bool {
        activeDownloadTasks[model.name] != nil
    }

    func downloadStatus(for model: TinyASRModel) -> TranscribeCppDownloadStatus? {
        downloadStatuses[model.name]
    }

    func startDownload(_ model: TinyASRModel) {
        guard
            activeDownloadTasks[model.name] == nil,
            let pack = TinyASRModelCatalog.pack(for: model.name),
            !pack.isInstalled
        else { return }
        activeDownloadTasks[model.name] = Task { [weak self] in
            guard let self else { return }
            await self.install(pack, displayName: model.displayName)
            self.activeDownloadTasks[model.name] = nil
        }
    }

    func cancelDownload(_ model: TinyASRModel) {
        activeDownloadTasks[model.name]?.cancel()
    }

    func deleteModel(_ model: TinyASRModel) {
        guard let pack = TinyASRModelCatalog.pack(for: model.name) else { return }
        objectWillChange.send()
        removeInstalled(pack)
        installedStates[model.name] = nil
        // The shared files belong to whoever has a pack left.
        if !TinyASRModelCatalog.packs.contains(where: \.isInstalled) {
            TinyASRModelCatalog.sharedAssets.forEach(removeInstalled)
            installedStates.removeAll()
        }
        NotificationCenter.default.post(
            name: .tinyASRModelDeleted,
            object: nil,
            userInfo: ["modelName": model.name]
        )
        onModelDeleted?(model.name)
        onModelsChanged?()
    }

    func showModelInFinder(_ model: TinyASRModel) {
        guard let pack = TinyASRModelCatalog.pack(for: model.name), pack.isInstalled else { return }
        NSWorkspace.shared.activateFileViewerSelecting([pack.installedFileURL])
    }

    // MARK: - Installation

    /// Fetches the pack's shared files first, then the pack, and unpacks each beside its destination.
    private func install(_ pack: TinyASRLanguagePack, displayName: String) async {
        let modelName = pack.modelName
        downloadStatuses[modelName] = TranscribeCppDownloadStatus(
            fractionCompleted: 0,
            message: String(localized: "Downloading..."),
            isIndeterminate: true
        )
        defer {
            downloadStatuses[modelName] = nil
            installedStates[modelName] = nil
            onModelsChanged?()
        }

        do {
            try await ensureSharedAssets()
            try Task.checkCancellation()
            downloadStatuses[modelName] = TranscribeCppDownloadStatus(
                fractionCompleted: 0,
                message: String(localized: "Downloading..."),
                isIndeterminate: false
            )
            try await install(
                pack,
                progress: { [weak self] fraction in
                    Task { @MainActor [weak self] in self?.updateDownloadProgress(fraction, for: modelName) }
                },
                willUnpack: {
                    self.downloadStatuses[modelName] = TranscribeCppDownloadStatus(
                        fractionCompleted: 1,
                        message: String(localized: "Installing..."),
                        isIndeterminate: true
                    )
                }
            )
            logger.notice("\(modelName, privacy: .public) installed")
        } catch is CancellationError {
            logger.notice("\(modelName, privacy: .public) download cancelled")
        } catch {
            reportFailure(error, for: displayName)
        }
    }

    /// Fetches the voice activity detector and language identifier once, however many packs download at once.
    private func ensureSharedAssets() async throws {
        let missing = TinyASRModelCatalog.sharedAssets.filter { !$0.isInstalled }
        guard !missing.isEmpty else { return }
        if let sharedAssetsTask {
            return try await sharedAssetsTask.value
        }
        // Unstructured, so it outlives the pack download that started it if that one is cancelled.
        let task = Task { [weak self] () throws -> Void in
            defer { self?.sharedAssetsTask = nil }
            for asset in missing {
                try await self?.install(asset, progress: nil)
            }
        }
        sharedAssetsTask = task
        try await task.value
    }

    /// Downloads an archive, checks its SHA-256, decompresses it, and writes the marker that makes it visible.
    /// `willUnpack` runs once the download and its checksum are done, when there is no progress left to show.
    private func install(
        _ item: any TinyASRDownloadable,
        progress: (@Sendable (Double) -> Void)?,
        willUnpack: (() -> Void)? = nil
    ) async throws {
        let fileManager = FileManager.default
        let directory = TinyASRModelCatalog.installationDirectory
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let archive = directory.appendingPathComponent("\(item.archiveFileName).partial", isDirectory: false)
        let unpacking = directory.appendingPathComponent("\(item.installedFileName).partial", isDirectory: false)

        do {
            if regularFileSize(at: archive) > item.expectedFileSize {
                try? fileManager.removeItem(at: archive)
            }
            if regularFileSize(at: archive) < item.expectedFileSize {
                try await download(item, to: archive, progress: progress)
            }
            try Task.checkCancellation()

            let checksumTask = Task.detached(priority: .utility) {
                try await Self.sha256(of: archive)
            }
            let checksum = try await withTaskCancellationHandler {
                try await checksumTask.value
            } onCancel: {
                checksumTask.cancel()
            }
            try Task.checkCancellation()
            guard checksum == item.expectedSHA256 else {
                throw TinyASRInstallError.checksumMismatch(item.archiveFileName)
            }

            willUnpack?()
            try await Task.detached(priority: .utility) {
                try GzipDecoder.gunzip(fileAt: archive, to: unpacking)
            }.value
            try Task.checkCancellation()

            // The marker goes in last; until then `isInstalled` stays false for a half-finished install.
            try? fileManager.removeItem(at: item.installedFileURL)
            try fileManager.moveItem(at: unpacking, to: item.installedFileURL)
            try item.expectedSHA256.write(to: item.checksumFileURL, atomically: true, encoding: .utf8)
            try? fileManager.removeItem(at: archive)
        } catch {
            try? fileManager.removeItem(at: unpacking)
            // A failed download keeps its bytes for resuming; a cancelled one starts over.
            if error is CancellationError { try? fileManager.removeItem(at: archive) }
            throw error
        }
    }

    private func download(
        _ item: any TinyASRDownloadable,
        to archive: URL,
        progress: (@Sendable (Double) -> Void)?
    ) async throws {
        var attempt = 1
        while true {
            try Task.checkCancellation()
            let operation = TranscribeCppDownloadOperation(
                destinationURL: archive,
                expectedByteCount: item.expectedFileSize,
                progressHandler: progress ?? { _ in }
            )
            do {
                _ = try await operation.start(from: item.downloadURL)
                return
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
                if case .invalidRangeResponse? = error as? TranscribeCppDownloadError {
                    try? FileManager.default.removeItem(at: archive)
                }
                guard attempt < Self.maximumDownloadAttempts, Self.isRetryable(error) else { throw error }
                logger.warning(
                    "\(item.archiveFileName, privacy: .public) download attempt \(attempt, privacy: .public) failed; resuming: \(error.localizedDescription, privacy: .public)"
                )
                try await Task.sleep(for: .seconds(attempt))
                attempt += 1
            }
        }
    }

    private func removeInstalled(_ item: any TinyASRDownloadable) {
        try? FileManager.default.removeItem(at: item.installedFileURL)
        try? FileManager.default.removeItem(at: item.checksumFileURL)
    }

    private func updateDownloadProgress(_ fraction: Double, for modelName: String) {
        guard fraction.isFinite, (0...1).contains(fraction) else { return }
        let currentFraction = downloadStatuses[modelName]?.fractionCompleted ?? 0
        guard fraction == 0 || fraction > currentFraction else { return }
        downloadStatuses[modelName] = TranscribeCppDownloadStatus(
            fractionCompleted: fraction,
            message: String(localized: "Downloading..."),
            isIndeterminate: false
        )
    }

    private func reportFailure(_ error: Error, for displayName: String) {
        logger.error("\(displayName, privacy: .public) download failed: \(error, privacy: .public)")
        NotificationManager.shared.showNotification(
            title: String(localized: "\(displayName) download failed"),
            type: .error
        )
    }

    private func regularFileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true else { return 0 }
        return Int64(values?.fileSize ?? 0)
    }

    nonisolated private static func isRetryable(_ error: Error) -> Bool {
        if let downloadError = error as? TranscribeCppDownloadError {
            switch downloadError {
            case .invalidRangeResponse, .incompleteDownload:
                return true
            case .httpStatus(let statusCode):
                return statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode)
            }
        }
        // Retry non-cancellation URL failures while retaining downloaded bytes.
        return error is URLError
    }

    nonisolated private static func sha256(of fileURL: URL) async throws -> String {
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

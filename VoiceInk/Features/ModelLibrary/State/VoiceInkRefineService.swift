import Combine
import Foundation
import OSLog

enum VoiceInkRefineAvailability: Equatable {
    case available
    case unsupportedIntel
    case insufficientMemory
}

enum VoiceInkRefineError: LocalizedError {
    case unavailable(VoiceInkRefineModel)
    case modelNotDownloaded(VoiceInkRefineModel)

    var errorDescription: String? {
        switch self {
        case .unavailable(let model):
            return String(
                localized: "\(model.displayName) requires an Apple silicon Mac with at least \(model.minimumMemoryGB) GB of memory."
            )
        case .modelNotDownloaded(let model):
            return String(localized: "\(model.displayName) is not downloaded.")
        }
    }
}

final class VoiceInkRefineService: ObservableObject {
    static let mini = VoiceInkRefineService(model: .mini)
    static let v1 = VoiceInkRefineService(model: .v1)

    /// Every Refine model, in catalog order.
    static var all: [VoiceInkRefineService] {
        VoiceInkRefineModel.allCases.map(service(for:))
    }

    static func service(for model: VoiceInkRefineModel) -> VoiceInkRefineService {
        switch model {
        case .mini: return mini
        case .v1: return v1
        }
    }

    static func service(named name: String?) -> VoiceInkRefineService? {
        name.flatMap(VoiceInkRefineModel.init(rawValue:)).map(service(for:))
    }

    static var isAnyAvailableInModes: Bool {
        all.contains { $0.isAvailableInModes }
    }

    static var availableModelNames: [String] {
        all.filter(\.isAvailableInModes).map(\.modelName)
    }

    /// The first downloaded model in catalog order, or Mini when none is downloaded.
    static var defaultModelName: String {
        (all.first { $0.isAvailableInModes } ?? mini).modelName
    }

    /// The requested model when it is ready to use, otherwise the default.
    static func resolvedModelName(_ requested: String?) -> String {
        if let service = service(named: requested), service.isAvailableInModes {
            return service.modelName
        }
        return defaultModelName
    }

    // One inference process serves every model; it reloads when the model folder changes.
    private static let inferenceClient = VoiceInkRefineXPCClient()

    static func unloadPreparedModelIfNeeded() async {
        await inferenceClient.shutdownPreparedModelIfNeeded()
    }

    static func keepPreparedModelWarmForRecording() async {
        await inferenceClient.keepPreparedModelWarmForRecording()
    }

    let model: VoiceInkRefineModel

    var modelName: String { model.rawValue }

    @Published private(set) var isDownloaded = false
    @Published private(set) var isDownloading = false
    @Published private(set) var downloadProgress = 0.0
    private(set) var downloadedBytes: Int64 = 0
    private(set) var totalDownloadBytes: Int64
    private(set) var isFinalizingDownload = false
    @Published private(set) var downloadError: String?
    /// The previous release is installed and stays in use until the current one is downloaded.
    private var needsUpdate = false

    let availability: VoiceInkRefineAvailability

    var isAvailableInModes: Bool {
        availability == .available && isDownloaded
    }

    var downloadedModelURL: URL? {
        isDownloaded ? snapshotURL : nil
    }

    var unavailableDescription: String? {
        switch availability {
        case .available:
            return nil
        case .unsupportedIntel:
            return String(localized: "Available on Apple silicon Macs with at least \(model.minimumMemoryGB) GB of memory.")
        case .insufficientMemory:
            return String(localized: "Requires at least \(model.minimumMemoryGB) GB of memory.")
        }
    }

    private let logger = Logger(
        subsystem: "com.prakashjoshipax.voiceink",
        category: "VoiceInkRefineService"
    )
    private let modelRootDirectory: URL
    // Downloads land here and replace the install only once every file is verified.
    private let stagingDirectory: URL
    private var downloadTask: Task<Void, Never>?

    private init(
        model: VoiceInkRefineModel,
        architectureIsAppleSilicon: Bool = SystemArchitecture.isAppleSilicon,
        physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    ) {
        self.model = model
        totalDownloadBytes = model.totalBytes

        if !architectureIsAppleSilicon {
            availability = .unsupportedIntel
        } else if physicalMemory < UInt64(model.minimumMemoryGB) * 1_024 * 1_024 * 1_024 {
            availability = .insufficientMemory
        } else {
            availability = .available
        }

        modelRootDirectory = AppDirectories.downloads
            .appendingPathComponent(model.folderName)
        stagingDirectory = AppDirectories.downloads
            .appendingPathComponent("\(model.folderName)-download")

        refreshDownloadedState()

        if needsUpdate {
            Task { @MainActor [weak self] in
                self?.startDownload()
            }
        }
    }

    @MainActor
    func startDownload() {
        guard availability == .available, !isDownloaded || needsUpdate, downloadTask == nil else {
            return
        }

        downloadTask = Task { [weak self] in
            await self?.downloadModel()
        }
    }

    @MainActor
    func cancelDownload() {
        downloadTask?.cancel()
    }

    @MainActor
    func deleteModel() async {
        cancelDownload()
        await Self.inferenceClient.shutdown()

        do {
            if FileManager.default.fileExists(atPath: modelRootDirectory.path) {
                try FileManager.default.removeItem(at: modelRootDirectory)
            }
            try? FileManager.default.removeItem(at: stagingDirectory)
            downloadProgress = 0
            downloadedBytes = 0
            isFinalizingDownload = false
            downloadError = nil
            refreshDownloadedState()
            NotificationCenter.default.post(name: .AppSettingsDidChange, object: nil)
        } catch {
            downloadError = error.localizedDescription
            logger.error("Failed to delete \(self.modelName, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Mini's model card requires its exact system prompt, so only V1 keeps receiving saved vocabulary.
    static func prompt(for model: VoiceInkRefineModel, vocabulary: RecordingVocabulary, cue: String) -> String {
        [model.systemPrompt, model == .v1 ? vocabulary.systemPromptSection : "", cue].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Refine models get their fixed system prompt, the mode's correction cue and the transcript, never captured context.
    func enhance(transcript: String, vocabulary: RecordingVocabulary, cue: String = "") async throws -> String {
        guard availability == .available else {
            throw VoiceInkRefineError.unavailable(model)
        }
        guard isDownloaded, let snapshotURL else {
            throw VoiceInkRefineError.modelNotDownloaded(model)
        }

        return try await Self.inferenceClient.enhance(
            transcript: transcript,
            modelDirectory: snapshotURL,
            systemPrompt: Self.prompt(for: model, vocabulary: vocabulary, cue: cue)
        )
    }

    func prepareForRecording() async {
        guard availability == .available, isDownloaded, let snapshotURL else {
            return
        }

        do {
            try await Self.inferenceClient.prepare(
                modelDirectory: snapshotURL,
                systemPrompt: model.systemPrompt
            )
        } catch is CancellationError {
        } catch {
            logger.error(
                "Background model preparation failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    @MainActor
    private func downloadModel() async {
        downloadProgress = 0
        downloadedBytes = 0
        totalDownloadBytes = model.totalBytes
        isFinalizingDownload = false
        downloadError = nil
        isDownloading = true

        defer {
            isDownloading = false
            isFinalizingDownload = false
            downloadTask = nil
        }

        #if arch(arm64)
            let installDirectory = modelRootDirectory
            let stagingDirectory = self.stagingDirectory
            let files = model.files
            let downloader = VoiceInkRefineModelDownloader(
                repositoryID: model.repositoryID,
                revision: model.revision,
                modelRootDirectory: stagingDirectory,
                files: files
            )
            let progressTask = Task { @MainActor [weak self, downloader] in
                while !Task.isCancelled {
                    self?.applyDownloadProgress(downloader.progress)
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            defer {
                progressTask.cancel()
            }

            do {
                let downloadOperation = Task.detached(priority: .utility) {
                    try VoiceInkRefineModelDownloader.stageReusableFiles(
                        from: installDirectory,
                        to: stagingDirectory,
                        files: files
                    )
                    try await downloader.download()
                }
                defer {
                    downloadOperation.cancel()
                }

                try await withTaskCancellationHandler {
                    try await downloadOperation.value
                } onCancel: {
                    downloadOperation.cancel()
                }
                try Task.checkCancellation()
                applyDownloadProgress(downloader.progress)
                let replacesInstalledModel = isDownloaded
                try VoiceInkRefineModelDownloader.installStagedSnapshot(
                    from: stagingDirectory,
                    to: installDirectory
                )
                if replacesInstalledModel {
                    // The inference process still holds the old weights; the next request loads the new ones.
                    await Self.inferenceClient.shutdown()
                }
                refreshDownloadedState()
                downloadProgress = isDownloaded ? 1 : 0
                NotificationCenter.default.post(name: .AppSettingsDidChange, object: nil)
            } catch is CancellationError {
                cleanupCancelledDownload()
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    cleanupCancelledDownload()
                } else {
                    downloadError = error.localizedDescription
                    logger.error("Failed to download \(self.modelName, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        #else
            downloadError = VoiceInkRefineError.unavailable(model).localizedDescription
        #endif
    }

    private func cleanupCancelledDownload() {
        try? FileManager.default.removeItem(at: stagingDirectory)
        downloadProgress = 0
        downloadedBytes = 0
        refreshDownloadedState()
        downloadError = nil
    }

    private var snapshotURL: URL? {
        #if arch(arm64)
            return VoiceInkRefineModelDownloader.snapshotDirectory(
                in: modelRootDirectory,
                repositoryID: model.repositoryID,
                revision: model.revision
            )
        #else
            return nil
        #endif
    }

    private func refreshDownloadedState() {
        guard let snapshotURL else {
            isDownloaded = false
            needsUpdate = false
            return
        }

        let hasCurrentRelease = VoiceInkRefineModelDownloader.isSnapshotComplete(
            at: snapshotURL,
            files: model.files
        )
        needsUpdate = !hasCurrentRelease && model.previousFiles.map {
            VoiceInkRefineModelDownloader.isSnapshotComplete(at: snapshotURL, files: $0)
        } == true
        isDownloaded = hasCurrentRelease || needsUpdate
    }

    @MainActor
    private func applyDownloadProgress(
        _ progress: VoiceInkRefineDownloadProgress
    ) {
        downloadedBytes = progress.downloadedBytes
        totalDownloadBytes = progress.totalBytes
        isFinalizingDownload = progress.isFinalizing
        downloadProgress = progress.totalBytes > 0
            ? min(1, Double(progress.downloadedBytes) / Double(progress.totalBytes))
            : 0
    }
}

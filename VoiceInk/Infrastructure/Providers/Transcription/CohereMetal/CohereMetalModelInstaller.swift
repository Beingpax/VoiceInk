import CohereMetal
import Foundation
import os

enum CohereMetalInstallError: LocalizedError {
    case checksumMismatch(String)

    var errorDescription: String? {
        switch self {
        case .checksumMismatch(let file):
            return "The downloaded \(file) is damaged."
        }
    }
}

/// Downloads and verifies a Cohere Metal bundle in a staging folder, then moves it into place.
enum CohereMetalModelInstaller {
    private static let maximumAttempts = 3
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "CohereMetalInstaller")

    enum Phase: Sendable {
        case downloading(Double)
        case verifying
    }

    static func install(_ bundle: CohereMetalBundle, onPhase: @escaping @Sendable (Phase) -> Void) async throws {
        let fileManager = FileManager.default
        let staging = bundle.stagingDirectory
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)

        let total = Double(bundle.totalSize)
        var finishedBytes: Int64 = 0
        for file in bundle.files {
            try Task.checkCancellation()
            let target = staging.appendingPathComponent(file.name)
            let marker = staging.appendingPathComponent(".\(file.name).sha256")
            if fileSize(target) == file.size, (try? String(contentsOf: marker, encoding: .utf8)) == file.sha256 {
                finishedBytes += file.size
                continue
            }
            try? fileManager.removeItem(at: target)
            try? fileManager.removeItem(at: marker)

            let partial = staging.appendingPathComponent("\(file.name).partial")
            if fileSize(partial) > file.size { try? fileManager.removeItem(at: partial) }
            let base = finishedBytes
            // A damaged file, often one resumed from a stale partial, gets one clean download before giving up.
            for attempt in 1...2 {
                if fileSize(partial) < file.size {
                    try await download(bundle.downloadURL(for: file), to: partial, size: file.size) { fraction in
                        onPhase(.downloading((Double(base) + fraction * Double(file.size)) / total))
                    }
                }

                onPhase(.verifying)
                let checksum = try await Task.detached(priority: .utility) {
                    try CohereMetalSupport.sha256(of: partial)
                }.value
                if fileSize(partial) == file.size, checksum == file.sha256 { break }
                try? fileManager.removeItem(at: partial)
                guard attempt == 1 else { throw CohereMetalInstallError.checksumMismatch(file.name) }
                logger.warning("\(file.name, privacy: .public) failed its checksum; downloading it again")
                onPhase(.downloading(Double(base) / total))
            }
            try fileManager.moveItem(at: partial, to: target)
            try file.sha256.write(to: marker, atomically: true, encoding: .utf8)
            finishedBytes += file.size
            onPhase(.downloading(Double(finishedBytes) / total))
        }

        try Task.checkCancellation()

        // Swap the verified folder in, then write the marker that makes it visible.
        try? fileManager.removeItem(at: bundle.directory)
        try fileManager.createDirectory(at: bundle.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.moveItem(at: staging, to: bundle.directory)
        for file in bundle.files {
            try? fileManager.removeItem(at: bundle.directory.appendingPathComponent(".\(file.name).sha256"))
        }
        try bundle.markerContents.write(to: bundle.markerURL, atomically: true, encoding: .utf8)
        logger.notice("\(bundle.modelName, privacy: .public) GPU engine installed")

        // Compile the GPU kernels now, so the first dictation doesn't wait for them.
        let folder = bundle.directory
        Task.detached(priority: .utility) { _ = try? CohereTranscriber(folder: folder) }
    }

    // MARK: - Download

    private static func download(
        _ url: URL,
        to partial: URL,
        size: Int64,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var attempt = 1
        while true {
            try Task.checkCancellation()
            let operation = TranscribeCppDownloadOperation(destinationURL: partial, expectedByteCount: size, progressHandler: progress)
            do {
                _ = try await operation.start(from: url)
                return
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
                if case .invalidRangeResponse? = error as? TranscribeCppDownloadError {
                    try? FileManager.default.removeItem(at: partial)
                }
                guard attempt < maximumAttempts, isRetryable(error) else { throw error }
                logger.warning("GPU model download attempt \(attempt, privacy: .public) failed; resuming: \(error.localizedDescription, privacy: .public)")
                try await Task.sleep(for: .seconds(attempt))
                attempt += 1
            }
        }
    }

    private static func isRetryable(_ error: Error) -> Bool {
        if let error = error as? TranscribeCppDownloadError {
            switch error {
            case .invalidRangeResponse, .incompleteDownload: return true
            case .httpStatus(let status): return status == 408 || status == 429 || (500...599).contains(status)
            }
        }
        return error is URLError
    }

    /// True when the GPU files can't be fetched as pinned (gone, refused or damaged), so retrying won't help.
    static func isUnavailable(_ error: Error) -> Bool {
        if case .checksumMismatch? = error as? CohereMetalInstallError { return true }
        if case .httpStatus(let status)? = error as? TranscribeCppDownloadError {
            return (400...499).contains(status) && status != 408 && status != 429
        }
        return false
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true else { return 0 }
        return Int64(values?.fileSize ?? 0)
    }
}

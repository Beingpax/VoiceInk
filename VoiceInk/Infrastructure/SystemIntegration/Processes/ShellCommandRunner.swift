import Darwin
import Foundation
import os

struct ShellCommandResult {
    let status: Int32
    let stdout: String
    let stderr: String
}

enum ShellCommandError: Error {
    case launchFailed(String)
    case timedOut
}

/// Runs a zsh command, feeding stdin and draining output while it runs so full pipes never stall it.
enum ShellCommandRunner {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "ShellCommandRunner")

    /// `environment` is built off the caller's thread, since finding the shell's PATH can block.
    /// Pass nil for `standardInput` to give the command no input at all.
    static func run(
        command: String,
        environment: @escaping @Sendable () -> [String: String],
        standardInput: String?,
        timeout: TimeInterval
    ) async throws -> ShellCommandResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(
                    with: Result {
                        try execute(
                            command: command,
                            environment: environment(),
                            standardInput: standardInput,
                            timeout: timeout
                        )
                    })
            }
        }
    }

    private static func execute(
        command: String,
        environment: [String: String],
        standardInput: String?,
        timeout: TimeInterval
    ) throws -> ShellCommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.environment = environment

        let inputPipe = standardInput.map { _ in Pipe() }
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe ?? FileHandle.nullDevice
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let outputCollector = PipeOutputCollector(handle: outputPipe.fileHandleForReading)
        let errorCollector = PipeOutputCollector(handle: errorPipe.fileHandleForReading)
        let outputCollectors = [outputCollector, errorCollector]
        let inputWriteGroup = DispatchGroup()

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in semaphore.signal() }

        do {
            try process.run()
        } catch {
            try? inputPipe?.fileHandleForWriting.close()
            outputCollectors.forEach { $0.stop() }
            throw ShellCommandError.launchFailed(error.localizedDescription)
        }

        let timeoutDeadline = DispatchTime.now() + timeout
        if let standardInput, let inputPipe {
            startWritingStandardInput(standardInput, to: inputPipe.fileHandleForWriting, group: inputWriteGroup)
        }

        if semaphore.wait(timeout: timeoutDeadline) == .timedOut {
            terminate(process, semaphore: semaphore)
            try? inputPipe?.fileHandleForWriting.close()
            _ = waitForCollectors(outputCollectors, timeout: 1)
            outputCollectors.forEach { $0.stop() }
            _ = waitForGroup(inputWriteGroup, timeout: 1)
            throw ShellCommandError.timedOut
        }

        _ = waitForCollectors(outputCollectors, timeout: 2)
        outputCollectors.forEach { $0.stop() }
        _ = waitForGroup(inputWriteGroup, timeout: 1)

        return ShellCommandResult(
            status: process.terminationStatus,
            stdout: outputCollector.stringValue(),
            stderr: errorCollector.stringValue()
        )
    }

    private static func startWritingStandardInput(_ input: String, to handle: FileHandle, group: DispatchGroup) {
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            defer {
                try? handle.close()
                group.leave()
            }

            guard let inputData = input.data(using: .utf8),
                !inputData.isEmpty
            else {
                return
            }

            // Without this, a command that exits before reading stdin kills the app with SIGPIPE.
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)

            do {
                try handle.write(contentsOf: inputData)
            } catch {
                // The command may exit before reading stdin; its exit status is handled separately.
            }
        }
    }

    private static func terminate(_ process: Process, semaphore: DispatchSemaphore) {
        guard process.isRunning else { return }

        let targets = processTreeTargets(rootPID: process.processIdentifier)
        signalTargets(targets, signal: SIGTERM)
        let didExitAfterTerminate = semaphore.wait(timeout: .now() + 2) == .success

        let remainingTargets = targets.filter(isProcessRunning)
        if !remainingTargets.isEmpty {
            signalTargets(remainingTargets, signal: SIGKILL)
        }

        if !didExitAfterTerminate,
            semaphore.wait(timeout: .now() + 1) == .timedOut
        {
            logger.error(
                "Shell command process \(process.processIdentifier, privacy: .public) did not exit after SIGKILL")
        }
    }

    private static func processTreeTargets(rootPID: pid_t) -> [pid_t] {
        Array(descendants(of: rootPID).reversed()) + [rootPID]
    }

    private static func signalTargets(_ pids: [pid_t], signal: Int32) {
        for pid in pids {
            if kill(pid, signal) != 0 && errno != ESRCH {
                logger.error(
                    "Failed to signal shell command process \(pid, privacy: .public): errno \(errno, privacy: .public)"
                )
            }
        }
    }

    private static func isProcessRunning(_ pid: pid_t) -> Bool {
        errno = 0
        if kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    private static func descendants(of rootPID: pid_t) -> [pid_t] {
        var result: [pid_t] = []
        var queue = [rootPID]
        var visited = Set<pid_t>()

        while let parentPID = queue.first {
            queue.removeFirst()
            guard visited.insert(parentPID).inserted else { continue }

            let childPIDs = children(of: parentPID)
            result.append(contentsOf: childPIDs)
            queue.append(contentsOf: childPIDs)
        }

        return result
    }

    private static func children(of parentPID: pid_t) -> [pid_t] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-P", "\(parentPID)"]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()
        let outputCollector = PipeOutputCollector(handle: outputPipe.fileHandleForReading)

        do {
            try process.run()
        } catch {
            outputCollector.stop()
            return []
        }

        process.waitUntilExit()
        _ = waitForCollectors([outputCollector], timeout: 0.5)
        outputCollector.stop()

        guard process.terminationStatus == 0 else {
            return []
        }

        let output = outputCollector.stringValue()
        return
            output
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    private static func waitForGroup(_ group: DispatchGroup, timeout: TimeInterval) -> Bool {
        group.wait(timeout: .now() + timeout) == .success
    }

    private static func waitForCollectors(_ collectors: [PipeOutputCollector], timeout: TimeInterval) -> Bool {
        let deadline = DispatchTime.now() + timeout
        return collectors.allSatisfy { $0.wait(until: deadline) }
    }
}

private final class PipeOutputCollector {
    private let handle: FileHandle
    private let buffer = LockedDataBuffer()
    private let drainTracker = PipeDrainTracker()
    private let stopLock = NSLock()
    private var stopped = false

    init(handle: FileHandle) {
        self.handle = handle
        handle.readabilityHandler = { [weak self] handle in
            self?.readAvailableData(from: handle)
        }
    }

    func stop() {
        stopLock.lock()
        guard !stopped else {
            stopLock.unlock()
            return
        }
        stopped = true
        stopLock.unlock()

        handle.readabilityHandler = nil
        drainTracker.finish()
    }

    func wait(until deadline: DispatchTime) -> Bool {
        drainTracker.wait(until: deadline)
    }

    func stringValue() -> String {
        buffer.stringValue()
    }

    private func readAvailableData(from handle: FileHandle) {
        let data = handle.availableData
        if data.isEmpty {
            drainTracker.finish()
        } else {
            buffer.append(data)
        }
    }
}

private final class PipeDrainTracker {
    private let lock = NSLock()
    private let group = DispatchGroup()
    private var didFinish = false

    init() {
        group.enter()
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }

        guard !didFinish else { return }
        didFinish = true
        group.leave()
    }

    func wait(until deadline: DispatchTime) -> Bool {
        group.wait(timeout: deadline) == .success
    }
}

private final class LockedDataBuffer {
    private let lock = NSLock()
    private var data = Data()

    func append(_ newData: Data) {
        guard !newData.isEmpty else { return }
        lock.lock()
        data.append(newData)
        lock.unlock()
    }

    func stringValue() -> String {
        lock.lock()
        let value = data
        lock.unlock()
        return String(data: value, encoding: .utf8) ?? ""
    }
}

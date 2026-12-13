import Darwin
import Foundation

enum CodexError: String, LocalizedError {
    case missing = "Install Codex CLI and make codex available on your login PATH."
    case login = "Run codex login with file-based CLI authentication, then reconnect."
    case incompatible = "Install Codex CLI 0.177.4 and reconnect. VoiceInk requires its verified tool policy."
    case isolation = "Codex could not start an isolated read-only session. Check managed Codex settings."
    case model = "Refresh Codex models and choose an available model, reasoning effort and speed."
    case failed = "Codex enhancement failed. Check your connection, account usage and model access."
    case timeout = "Codex timed out. Check your connection or increase the enhancement timeout."
    case disconnected = "Codex stopped unexpectedly. Reconnect or update Codex CLI."

    var errorDescription: String? { rawValue }
}

final class CodexDeadline: @unchecked Sendable {
    private let lock = NSLock()
    private var end: DispatchTime
    private var cancelled = false

    init(seconds: Double? = nil) { end = seconds.map { .now() + $0 } ?? .distantFuture }

    func limit(to seconds: Double) {
        lock.withLock { end = min(end, .now() + seconds) }
    }

    func cancel() { lock.withLock { cancelled = true } }

    func check() throws {
        try lock.withLock {
            if cancelled { throw CancellationError() }
            if DispatchTime.now() >= end { throw CodexError.timeout }
        }
    }
}

typealias CodexMessage = [String: Any]

protocol CodexTransport: AnyObject {
    var running: Bool { get }
    func send(_ message: CodexMessage, by deadline: CodexDeadline) throws
    func receive(by deadline: CodexDeadline) throws -> CodexMessage
    func close()
}

/// One exclusive owner drives both pipes. No prompts in argv, the environment or diagnostics.
final class CodexProcess: CodexTransport {
    private var child: ProcessGroupLeader?
    private let executableOverride: URL?
    private let loginHome: URL?
    private let input = Pipe()
    private let output = Pipe()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var buffer = Data()
    private let closeLock = NSLock()
    private var closed = false
    var running: Bool {
        closeLock.withLock {
            guard !closed, let child else { return false }
            do { return try child.exitInformation() == nil } catch { return false }
        }
    }
    var pid: Int32 { closeLock.withLock { child?.pid ?? -1 } }

    init(executable: URL? = nil, loginHome: URL? = nil) {
        executableOverride = executable
        self.loginHome = loginHome
    }

    private func start(by deadline: CodexDeadline) throws {
        let files = FileManager.default
        var environment = ShellCommandEnvironment.commandEnvironment()
        func locate() -> URL? {
            environment["PATH"]?.split(separator: ":")
                .filter { $0.hasPrefix("/") }
                .map { URL(fileURLWithPath: String($0)).appendingPathComponent("codex") }
                .first { files.isExecutableFile(atPath: $0.path) }
        }
        if executableOverride == nil && locate() == nil { environment["PATH"] = ShellCommandEnvironment.accountLoginPATH() }
        guard let executable = executableOverride ?? locate() else { throw CodexError.missing }

        let source = loginHome ?? ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? files.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let home = root.appendingPathComponent("codex")
        let cwd = root.appendingPathComponent("empty")
        do {
            try deadline.check()
            try closeLock.withLock {
                guard !closed else { throw CancellationError() }
                try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                try files.createDirectory(at: home, withIntermediateDirectories: false)
                try files.createDirectory(at: cwd, withIntermediateDirectories: false)
                // Codex refreshes the login under auth.lock. All private homes must share the same lock.
                for name in ["auth.json", "auth.lock"] {
                    try files.createSymbolicLink(at: home.appendingPathComponent(name),
                                                 withDestinationURL: source.appendingPathComponent(name))
                }
            }
            environment["HOME"] = root.path
            environment["CODEX_HOME"] = home.path
            let catalog = root.appendingPathComponent("models.json")
            func spawn(_ arguments: [String], catalogOnly: Bool) throws -> ProcessGroupLeader {
                var actions: posix_spawn_file_actions_t?
                let check = ProcessGroupLeader.check
                try check(posix_spawn_file_actions_init(&actions))
                defer { posix_spawn_file_actions_destroy(&actions) }
                if #available(macOS 26, *) {
                    try check(posix_spawn_file_actions_addchdir(&actions, cwd.path))
                } else {
                    try check(posix_spawn_file_actions_addchdir_np(&actions, cwd.path))
                }
                try check(posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0))
                if catalogOnly {
                    try check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
                    try check(posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, catalog.path, O_WRONLY | O_CREAT | O_EXCL, 0o600))
                } else {
                    try check(posix_spawn_file_actions_adddup2(&actions, input.fileHandleForReading.fileDescriptor, STDIN_FILENO))
                    try check(posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, STDOUT_FILENO))
                }
                return try closeLock.withLock {
                    try deadline.check()
                    guard !closed else { throw CancellationError() }
                    let leader = try ProcessGroupLeader.spawn(
                        executable: executable.path, arguments: [executable.path] + arguments,
                        environment: environment, fileActions: &actions
                    )
                    child = leader
                    return leader
                }
            }
            let discovery = try spawn(["debug", "models"], catalogOnly: true)
            while true {
                try deadline.check()
                let done = try closeLock.withLock {
                    guard !closed else { throw CancellationError() }
                    guard let exit = try discovery.exitInformation() else { return false }
                    stopChild()
                    guard exit.si_status == 0 else { throw CodexError.incompatible }
                    return true
                }
                if done { break }
                usleep(5_000)
            }
            let restricted = try CodexToolPolicy.restrict(Data(contentsOf: catalog))
            try restricted.write(to: catalog, options: .atomic)
            let writer = input.fileHandleForWriting.fileDescriptor
            let reader = output.fileHandleForReading.fileDescriptor
            guard fcntl(writer, F_SETNOSIGPIPE, 1) == 0,
                  fcntl(writer, F_SETFL, O_NONBLOCK) == 0,
                  fcntl(reader, F_SETFL, O_NONBLOCK) == 0 else { throw CodexError.isolation }
            _ = try spawn(["app-server", "--stdio"] + CodexToolPolicy.arguments(catalog: catalog), catalogOnly: false)
            try input.fileHandleForReading.close()
            try output.fileHandleForWriting.close()
        } catch {
            close()
            if error is CancellationError || error is CodexError { throw error }
            throw CodexError.incompatible
        }
    }

    func send(_ message: CodexMessage, by deadline: CodexDeadline) throws {
        if message["method"] as? String == "initialize" { try start(by: deadline) }
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                try deadline.check()
                let n = write(input.fileHandleForWriting.fileDescriptor, bytes.baseAddress! + offset, bytes.count - offset)
                if n > 0 { offset += n }
                else if errno == EAGAIN || errno == EINTR { usleep(5_000) }
                else { throw CodexError.disconnected }
            }
        }
    }

    func receive(by deadline: CodexDeadline) throws -> CodexMessage {
        var bytes = [UInt8](repeating: 0, count: 65536)
        while true {
            try deadline.check()
            if let end = buffer.firstIndex(of: 10) {
                defer { buffer.removeSubrange(...end) }
                guard let message = try? JSONSerialization.jsonObject(with: buffer[..<end]) as? CodexMessage
                else { throw CodexError.incompatible }
                return message
            }
            guard buffer.count < 8 * 1024 * 1024 else { throw CodexError.incompatible }
            let n = read(output.fileHandleForReading.fileDescriptor, &bytes, bytes.count)
            if n > 0 { buffer.append(contentsOf: bytes.prefix(n)) }
            else if n < 0 && (errno == EAGAIN || errno == EINTR) { usleep(5_000) }
            else { throw CodexError.disconnected }
        }
    }

    private func stopChild() {
        guard let child else { return }
        child.signalGroup(SIGKILL)
        _ = child.waitForOtherMembersToExit(timeout: 0.5)
        child.reap()
        self.child = nil
    }

    func close() {
        closeLock.withLock {
            guard !closed else { return }
            closed = true
            stopChild()
            try? FileManager.default.removeItem(at: root)
        }
    }

    deinit { close() }
}

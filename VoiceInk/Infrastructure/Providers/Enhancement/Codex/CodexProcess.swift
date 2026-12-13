import Darwin
import Foundation

enum CodexError: String, LocalizedError {
    case missing = "Install Codex CLI and make codex available on your login PATH."
    case login = "Run codex login with file-based CLI authentication, then reconnect."
    case incompatible = "Update Codex CLI and reconnect. VoiceInk requires a compatible stdio app-server."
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
    private let child = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var buffer = Data()
    private let closeLock = NSLock()
    private var closed = false
    var running: Bool { child.isRunning }
    var pid: Int32 { child.processIdentifier }

    init() throws {
        let files = FileManager.default
        var environment = ShellCommandEnvironment.commandEnvironment()
        func locate() -> URL? {
            environment["PATH"]?.split(separator: ":")
                .filter { $0.hasPrefix("/") }
                .map { URL(fileURLWithPath: String($0)).appendingPathComponent("codex") }
                .first { files.isExecutableFile(atPath: $0.path) }
        }
        if locate() == nil { environment["PATH"] = ShellCommandEnvironment.accountLoginPATH() }
        guard let executable = locate() else { throw CodexError.missing }

        let source = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? files.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let home = root.appendingPathComponent("codex")
        let cwd = root.appendingPathComponent("empty")
        do {
            try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try files.createDirectory(at: home, withIntermediateDirectories: false)
            try files.createDirectory(at: cwd, withIntermediateDirectories: false)
            // Only the CLI follows this link. Never import config.toml, projects, plugins or MCP definitions.
            try files.createSymbolicLink(at: home.appendingPathComponent("auth.json"),
                                         withDestinationURL: source.appendingPathComponent("auth.json"))
            environment["HOME"] = root.path
            environment["CODEX_HOME"] = home.path
            child.environment = environment
            child.executableURL = executable
            child.currentDirectoryURL = cwd
            let disabled = ["apps", "hooks", "plugin_hooks", "plugins", "shell_tool", "unified_exec",
                            "multi_agent", "image_generation", "browser_use", "computer_use", "view_image",
                            "memories", "js_repl", "code_mode", "apply_patch_freeform", "shell_snapshot"]
            child.arguments = ["app-server", "--stdio", "--enable", "skip_host_skill_discovery",
                               "-c", "web_search=\"disabled\"", "-c", "project_doc_max_bytes=0",
                               "-c", "history.persistence=\"none\""] + disabled.flatMap { ["--disable", $0] }
            child.standardInput = input
            child.standardOutput = output
            child.standardError = FileHandle.nullDevice
            let writer = input.fileHandleForWriting.fileDescriptor
            let reader = output.fileHandleForReading.fileDescriptor
            guard fcntl(writer, F_SETNOSIGPIPE, 1) == 0,
                  fcntl(writer, F_SETFL, O_NONBLOCK) == 0,
                  fcntl(reader, F_SETFL, O_NONBLOCK) == 0 else { throw CodexError.isolation }
            try child.run()
        } catch {
            try? files.removeItem(at: root)
            throw CodexError.incompatible
        }
    }

    func send(_ message: CodexMessage, by deadline: CodexDeadline) throws {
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

    func close() {
        closeLock.withLock {
            guard !closed else { return }
            closed = true
            if running { kill(pid, SIGKILL) }
            try? FileManager.default.removeItem(at: root)
        }
    }

    deinit { close() }
}

import Foundation

/// A server is leased exclusively until unsubscribe. Concurrent recordings never share pipes.
final class CodexPool: @unchecked Sendable {
    static let shared = CodexPool()
    private let lock = NSLock()
    private let launch: () throws -> CodexTransport
    private let idleSeconds: Double
    private var active: [ObjectIdentifier: (server: CodexServer, catalog: Int)] = [:]
    private var catalogGeneration = 0
    private var idle: CodexServer?
    private var idleGeneration = 0
    private var stopped = false

    init(idleSeconds: Double = 300, launch: @escaping () throws -> CodexTransport = { CodexProcess() }) {
        self.idleSeconds = idleSeconds
        self.launch = launch
    }

    func acquire(refresh: Bool = false) throws -> CodexServer {
        let (candidate, catalog) = try lock.withLock { () throws -> (CodexServer?, Int) in
            guard !stopped else { throw CancellationError() }
            if refresh { catalogGeneration += 1 }
            let candidate = idle
            idle = nil
            if let candidate {
                active[ObjectIdentifier(candidate)] = (candidate, catalogGeneration)
            }
            return (candidate, catalogGeneration)
        }
        if let candidate {
            if !refresh && candidate.transport.running { return candidate }
            release(candidate, reusable: false)
        }
        let server = CodexServer(transport: try launch())
        return try lock.withLock {
            guard !stopped else { server.transport.close(); throw CancellationError() }
            active[ObjectIdentifier(server)] = (server, catalog)
            return server
        }
    }

    func release(_ server: CodexServer, reusable: Bool, refreshed: Bool = false) {
        lock.withLock {
            guard let lease = active.removeValue(forKey: ObjectIdentifier(server)) else { return }
            guard reusable, !stopped, lease.catalog == catalogGeneration, refreshed || idle == nil else {
                server.transport.close()
                return
            }
            idle?.transport.close()
            idle = server
            idleGeneration += 1
            DispatchQueue.global().asyncAfter(deadline: .now() + idleSeconds) { [weak self, idleGeneration] in
                guard let self else { return }
                self.lock.withLock {
                    if self.idleGeneration == idleGeneration {
                        self.idle?.transport.close()
                        self.idle = nil
                    }
                }
            }
        }
    }

    func shutdown() {
        lock.withLock {
            stopped = true
            idle?.transport.close()
            idle = nil
            for lease in active.values { lease.server.transport.close() }
            active.removeAll()
        }
    }

    func catalog() async throws -> [CodexModel] {
        let deadline = CodexDeadline(seconds: 15)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global().async {
                    continuation.resume(with: Result {
                        let server = try self.acquire(refresh: true)
                        var reuse = false
                        defer { self.release(server, reusable: reuse, refreshed: true) }
                        try server.connect(by: deadline, refresh: true)
                        reuse = true
                        return server.models
                    })
                }
            }
        } onCancel: { deadline.cancel() }
    }
}

/// Queue-confined, single-use thread. Only the deadlines are touched by cancellation handlers.
final class CodexSession: @unchecked Sendable {
    let options: CodexOptions
    let recordingID: UUID
    private let pool: CodexPool
    private let queue = DispatchQueue(label: "VoiceInk.Codex")
    private let startup = CodexDeadline(seconds: 15)
    private let turn = CodexDeadline()
    private var server: CodexServer?
    private var failure: Error?
    private var consumed = false

    init(options: CodexOptions, recordingID: UUID = UUID(), pool: CodexPool = .shared) {
        self.options = options
        self.recordingID = recordingID
        self.pool = pool
        queue.async { self.prepare() }
    }

    func waitUntilPrepared() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }

    private func prepare() {
        do {
            try startup.check()
            let server = try pool.acquire()
            self.server = server
            try server.prepare(options, by: startup)
        } catch {
            failure = error
            release(reuse: false)
        }
    }

    private func release(reuse: Bool) {
        guard let server else { return }
        self.server = nil
        let reusable = reuse && (try? server.unsubscribe()) != nil
        pool.release(server, reusable: reusable)
    }

    func cancel() {
        startup.cancel()
        turn.cancel()
        queue.async { self.release(reuse: true) }
    }

    func enhance(system: String, user: String, timeout: Double) async throws -> String {
        try Task.checkCancellation()
        startup.limit(to: timeout)
        turn.limit(to: timeout)
        let answer: String = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    continuation.resume(with: Result {
                        try turn.check()
                        guard !consumed else { throw CodexError.failed }
                        consumed = true
                        if let failure { throw failure }
                        // A dead prepared process can be replaced only before attempting turn/start.
                        if server?.transport.running == false {
                            release(reuse: false)
                            let replacement = try pool.acquire()
                            server = replacement
                            do { try replacement.prepare(options, by: turn) }
                            catch { release(reuse: false); throw error }
                        }
                        guard let server else { throw CancellationError() }
                        do {
                            let text = try server.complete("""
                                # System Message
                                <SYSTEM_MESSAGE>
                                \(system)
                                </SYSTEM_MESSAGE>

                                # User Message Payload
                                <USER_MESSAGE_PAYLOAD>
                                \(user)
                                </USER_MESSAGE_PAYLOAD>
                                """, by: turn)
                            release(reuse: true)
                            return text
                        } catch {
                            release(reuse: false)
                            throw error
                        }
                    })
                }
            }
        } onCancel: { self.cancel() }
        try Task.checkCancellation()
        return answer
    }

    deinit { if let server { pool.release(server, reusable: false) } }
}

import Foundation

/// JSON-RPC 2.0 over NDJSON stdin/stdout of a child process.
///
/// Framing (api-design §2 / phase-4 spike, grok 0.2.93):
/// - One JSON object per line (NDJSON). No Content-Length headers.
/// - Requests (with `id`) written to stdin; responses + notifications on stdout.
/// - stderr lines are ignored here (caller may log via optional callback).
///
/// Correlation: integer request ids; pending continuations resolved when a
/// response with matching `id` arrives. Notifications (no `id`) are forwarded
/// on `notifications` AsyncStream.
public final class JSONRPCConnection: @unchecked Sendable {
    private let process: InteractiveProcess
    private let lock = JSONRPCLock()

    private var nextId: Int = 1
    private var pending: [Int: CheckedContinuation<JSONRPCResponse, Error>] = [:]
    private var pumpTask: Task<Void, Never>?
    private var closed = false
    private var started = false

    private let notificationContinuation: AsyncStream<JSONRPCNotification>.Continuation
    /// Server → client notifications (methods without `id`).
    ///
    /// Single-consumer stream. Prefer `onNotification` when the client must
    /// keep receiving across multiple turns without re-subscribing.
    public let notifications: AsyncStream<JSONRPCNotification>

    /// Optional sink for every notification (multicast alongside `notifications`).
    /// Set before `start()` for multi-turn clients (e.g. `ACPClient`).
    public var onNotification: (@Sendable (JSONRPCNotification) -> Void)?

    /// Optional sink for raw stderr lines (logs). Default discards.
    public var onStderrLine: (@Sendable (String) -> Void)?

    public init(process: InteractiveProcess) {
        self.process = process
        var cont: AsyncStream<JSONRPCNotification>.Continuation!
        self.notifications = AsyncStream { cont = $0 }
        self.notificationContinuation = cont
    }

    /// Convenience: spawn via `ProcessRunner.runInteractive`.
    public convenience init(
        runner: ProcessRunner = ProcessRunner(),
        configuration: ProcessConfiguration
    ) {
        self.init(process: runner.runInteractive(configuration))
    }

    /// Begin pumping stdout lines into response correlation / notification dispatch.
    public func start() {
        let should: Bool = lock.withLock {
            if started { return false }
            started = true
            return true
        }
        guard should else { return }

        pumpTask = Task { [weak self] in
            await self?.pump()
        }
    }

    /// Send a JSON-RPC request and await the correlated response.
    ///
    /// - Parameters:
    ///   - method: JSON-RPC method name.
    ///   - params: JSON-serializable params object (dictionary) or `nil`.
    /// - Returns: Decoded response (result or error payload).
    /// - Throws: `JSONRPCError` if the server returns an error object;
    ///   `ACPError` / `BridgeError` on transport failure.
    public func request(
        method: String,
        params: [String: Any]? = nil
    ) async throws -> Any? {
        let id = lock.withLock { () -> Int in
            let id = nextId
            nextId += 1
            return id
        }

        var envelope: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
        ]
        if let params {
            envelope["params"] = params
        }

        let line = try Self.encodeLine(envelope)

        let response: JSONRPCResponse = try await withCheckedThrowingContinuation { cont in
            let shouldWrite: Bool = lock.withLock {
                if closed {
                    cont.resume(throwing: ACPError.connectionClosed)
                    return false
                }
                pending[id] = cont
                return true
            }
            guard shouldWrite else { return }

            do {
                try process.write(line: line)
            } catch {
                let waiter: CheckedContinuation<JSONRPCResponse, Error>? = lock.withLock {
                    pending.removeValue(forKey: id)
                }
                waiter?.resume(throwing: error)
            }
        }

        if let error = response.error {
            throw error
        }
        return response.result
    }

    /// Send a JSON-RPC notification (no `id`, no response expected).
    public func notify(method: String, params: [String: Any]? = nil) throws {
        var envelope: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
        ]
        if let params {
            envelope["params"] = params
        }
        let line = try Self.encodeLine(envelope)
        try process.write(line: line)
    }

    /// Close stdin, cancel pump, fail pending requests, terminate child.
    public func close() {
        let waiters: [CheckedContinuation<JSONRPCResponse, Error>] = lock.withLock {
            closed = true
            let values = Array(pending.values)
            pending.removeAll()
            return values
        }
        for waiter in waiters {
            waiter.resume(throwing: ACPError.connectionClosed)
        }
        notificationContinuation.finish()
        try? process.closeStdin()
        process.terminate()
        pumpTask?.cancel()
        pumpTask = nil
    }

    deinit {
        close()
    }

    // MARK: - Pump

    private func pump() async {
        do {
            for try await event in process.events {
                if Task.isCancelled { break }
                switch event {
                case .stdoutLine(let line):
                    handleStdoutLine(line)
                case .stderrLine(let line):
                    onStderrLine?(line)
                case .exited:
                    failAllPending(ACPError.connectionClosed)
                    notificationContinuation.finish()
                    lock.withLock { closed = true }
                    return
                }
            }
        } catch {
            failAllPending(error)
            notificationContinuation.finish()
            lock.withLock { closed = true }
            return
        }

        failAllPending(ACPError.connectionClosed)
        notificationContinuation.finish()
        lock.withLock { closed = true }
    }

    private func handleStdoutLine(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return
        }

        // Response if `id` present (and not a notification-with-id mistake).
        if let rawId = object["id"], let id = JSONRPCID.fromJSON(rawId) {
            let response: JSONRPCResponse
            if let errObj = object["error"] as? [String: Any] {
                let code = (errObj["code"] as? Int)
                    ?? (errObj["code"] as? NSNumber)?.intValue
                    ?? -1
                let message = (errObj["message"] as? String) ?? "JSON-RPC error"
                response = JSONRPCResponse(
                    id: id,
                    error: JSONRPCError(code: code, message: message)
                )
            } else {
                response = JSONRPCResponse(id: id, result: object["result"])
            }

            let waiter: CheckedContinuation<JSONRPCResponse, Error>? = lock.withLock {
                switch id {
                case .int(let n):
                    return pending.removeValue(forKey: n)
                case .string:
                    // We only allocate int ids; ignore string-id responses.
                    return nil
                }
            }
            waiter?.resume(returning: response)
            return
        }

        // Notification: method without id.
        if let method = object["method"] as? String {
            let params = object["params"] as? [String: Any]
            let notification = JSONRPCNotification(method: method, params: params)
            onNotification?(notification)
            notificationContinuation.yield(notification)
        }
    }

    private func failAllPending(_ error: Error) {
        let waiters: [CheckedContinuation<JSONRPCResponse, Error>] = lock.withLock {
            let values = Array(pending.values)
            pending.removeAll()
            return values
        }
        for waiter in waiters {
            waiter.resume(throwing: error)
        }
    }

    private static func encodeLine(_ object: [String: Any]) throws -> String {
        guard JSONSerialization.isValidJSONObject(object) else {
            throw ACPError.invalidResponse(detail: "params not JSON-serializable")
        }
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        guard let line = String(data: data, encoding: .utf8) else {
            throw ACPError.invalidResponse(detail: "failed to encode UTF-8 JSON line")
        }
        return line
    }
}

// MARK: - Lock

private final class JSONRPCLock: @unchecked Sendable {
    private var unfair = os_unfair_lock_s()

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        os_unfair_lock_lock(&unfair)
        defer { os_unfair_lock_unlock(&unfair) }
        return try body()
    }
}

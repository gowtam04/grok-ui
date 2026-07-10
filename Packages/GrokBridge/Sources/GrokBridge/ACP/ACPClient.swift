import Foundation
import GrokDomain

/// Long-lived ACP transport: `grok agent stdio` + JSON-RPC 2.0.
///
/// Lifecycle (phase-4 spike, grok 0.2.93):
/// 1. Spawn: `grok --cwd <cwd> [--always-approve] [--model] [--agent] agent stdio`
///    (flags on parent `grok`; `agent stdio` only accepts debug flags).
/// 2. `initialize` with protocolVersion / clientInfo / capabilities.
/// 3. `session/new` with `{cwd, mcpServers: []}` and optional `_meta.agentProfile`.
/// 4. `session/prompt` with `{sessionId, prompt:[{type:"text",text:…}]}`.
/// 5. Map `session/update` notifications via `ACPEventMapper` → `StreamEvent`.
/// 6. On `session/prompt` result (`stopReason`) emit `.turnComplete` if not already.
///
/// Does **not** emit `.turnStarted` / `.transport` (SessionRuntime owns those).
/// Wire differences from generic api-design §2 are documented in `ACPTypes.swift`
/// and `docs/progress/phase-4-acp-spike.md` (authoritative).
public final class ACPClient: @unchecked Sendable {
    private let runner: ProcessRunner
    private let lock = ACPClientLock()

    private var connection: JSONRPCConnection?
    private var sessionId: String?
    private var started = false

    /// Active turn event sink (set only while `stream` is in flight).
    private var activeTurn: ActiveTurn?

    public init(runner: ProcessRunner = ProcessRunner()) {
        self.runner = runner
    }

    /// Whether `start` completed successfully (process up, initialize + session/new OK).
    public var isStarted: Bool {
        lock.withLock { started }
    }

    /// Active ACP session id from `session/new`, if any.
    public var currentSessionId: String? {
        lock.withLock { sessionId }
    }

    /// Spawn `grok agent stdio`, `initialize`, and `session/new`.
    ///
    /// - Throws: on spawn failure, initialize failure, or missing sessionId.
    ///   Caller (SessionRuntime) may fall back to streaming-json.
    public func start(config: SessionLaunchConfig) async throws {
        try lock.withLock {
            if started {
                throw ACPError.alreadyStarted
            }
        }

        let processConfig = Self.makeProcessConfiguration(config: config)
        let connection = JSONRPCConnection(runner: runner, configuration: processConfig)

        // Route notifications to the active turn (if any) for the connection lifetime.
        connection.onNotification = { [weak self] notification in
            self?.handleNotification(notification)
        }
        connection.start()

        do {
            // initialize
            // Wire (spike): protocolVersion "2024-11-05", clientInfo, capabilities {}.
            let initParams: [String: Any] = [
                "protocolVersion": ACPProtocol.clientProtocolVersion,
                "clientInfo": [
                    "name": ACPProtocol.clientName,
                    "version": ACPProtocol.clientVersion,
                ],
                "capabilities": [String: Any](),
            ]
            _ = try await connection.request(
                method: ACPMethod.initialize,
                params: initParams
            )

            // session/new — mcpServers required (spike); _meta.agentProfile optional.
            // api-design §2 shows agent under _meta only; CLI also takes --agent on spawn.
            var newParams: [String: Any] = [
                "cwd": config.cwd,
                "mcpServers": [Any](),
            ]
            if let agent = config.agentName, !agent.isEmpty {
                newParams["_meta"] = ["agentProfile": agent]
            }
            let newResult = try await connection.request(
                method: ACPMethod.sessionNew,
                params: newParams
            )
            guard let resultObj = newResult as? [String: Any],
                  let sid = resultObj["sessionId"] as? String,
                  !sid.isEmpty
            else {
                throw ACPError.missingSessionId
            }

            lock.withLock {
                self.connection = connection
                self.sessionId = sid
                self.started = true
            }
        } catch {
            connection.close()
            throw error
        }
    }

    /// Send one user prompt and yield mapped domain events for the turn.
    ///
    /// - Does not emit `.turnStarted`.
    /// - Emits mapped `session/update` events as they arrive (via connection callback).
    /// - After `session/prompt` returns, emits `.turnComplete` (mapper never does).
    public func stream(prompt: String) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish(throwing: ACPError.notConnected)
                    return
                }

                let snapshot: (connection: JSONRPCConnection, sessionId: String)? =
                    self.lock.withLock {
                        guard self.started,
                              let connection = self.connection,
                              let sessionId = self.sessionId
                        else {
                            return nil
                        }
                        return (connection, sessionId)
                    }

                guard let snapshot else {
                    continuation.finish(throwing: ACPError.notConnected)
                    return
                }

                let turn = ActiveTurn(continuation: continuation)
                self.lock.withLock { self.activeTurn = turn }

                defer {
                    self.lock.withLock {
                        if self.activeTurn === turn {
                            self.activeTurn = nil
                        }
                    }
                }

                do {
                    let params: [String: Any] = [
                        "sessionId": snapshot.sessionId,
                        "prompt": [
                            ["type": "text", "text": prompt],
                        ],
                    ]
                    // Result shape (spike): { "stopReason": "end_turn", "_meta": … }
                    // Mapper ignores success responses; we always close the turn here.
                    _ = try await snapshot.connection.request(
                        method: ACPMethod.sessionPrompt,
                        params: params
                    )

                    if !turn.markFinished() {
                        // already finished
                    } else {
                        continuation.yield(.turnComplete)
                        continuation.finish()
                    }
                } catch is CancellationError {
                    if turn.markFinished() {
                        continuation.yield(.turnComplete)
                        continuation.finish()
                    }
                } catch let rpc as JSONRPCError {
                    if turn.markFinished() {
                        continuation.yield(.failed(rpc.message))
                        continuation.finish()
                    }
                } catch {
                    if turn.markFinished() {
                        continuation.finish(throwing: error)
                    }
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Tear down the long-lived process and clear session state.
    public func stop() {
        let connection: JSONRPCConnection? = lock.withLock {
            let c = self.connection
            self.connection = nil
            self.sessionId = nil
            self.started = false
            self.activeTurn = nil
            return c
        }
        connection?.close()
    }

    deinit {
        stop()
    }

    // MARK: - Notifications

    private func handleNotification(_ notification: JSONRPCNotification) {
        guard let event = ACPEventMapper.mapNotification(
            method: notification.method,
            params: notification.params
        ) else {
            return
        }
        let turn: ActiveTurn? = lock.withLock { activeTurn }
        turn?.yield(event)
    }

    // MARK: - Process configuration

    /// Build argv for ACP stdio spawn.
    ///
    /// Spike-locked (parent flags, then subcommand):
    /// `grok --cwd <cwd> [--always-approve] [--model <id>] [--agent <name>] agent stdio`
    public static func makeProcessConfiguration(
        config: SessionLaunchConfig
    ) -> ProcessConfiguration {
        var arguments: [String] = [
            "--cwd", config.cwd,
        ]
        if config.autoApproveTools {
            arguments.append("--always-approve")
        }
        if let model = config.model, !model.isEmpty {
            arguments.append(contentsOf: ["--model", model])
        }
        if let agent = config.agentName, !agent.isEmpty {
            arguments.append(contentsOf: ["--agent", agent])
        }
        arguments.append(contentsOf: ["agent", "stdio"])

        return ProcessConfiguration(
            executableURL: URL(fileURLWithPath: config.grokPath),
            arguments: arguments
        )
    }
}

// MARK: - Active turn sink

/// Tracks the in-flight prompt stream so notifications can be forwarded safely.
private final class ActiveTurn: @unchecked Sendable {
    private let continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation
    private let lock = ACPClientLock()
    private var finished = false

    init(continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ event: StreamEvent) {
        let ok: Bool = lock.withLock { !finished }
        guard ok else { return }
        continuation.yield(event)
    }

    /// Returns `true` if this call transitioned finished false → true (caller should finish stream).
    func markFinished() -> Bool {
        lock.withLock {
            if finished { return false }
            finished = true
            return true
        }
    }
}

// MARK: - Lock

private final class ACPClientLock: @unchecked Sendable {
    private var unfair = os_unfair_lock_s()

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        os_unfair_lock_lock(&unfair)
        defer { os_unfair_lock_unlock(&unfair) }
        return try body()
    }
}

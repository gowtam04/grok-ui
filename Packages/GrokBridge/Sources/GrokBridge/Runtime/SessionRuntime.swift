import Foundation
import GrokDomain

// MARK: - Protocol

/// Main bridge API for chat session lifecycle (component-design §2.5, api-design §4.1).
public protocol SessionRuntimeProtocol: AnyObject {
    var events: AsyncStream<StreamEvent> { get }
    var isBusy: Bool { get }

    func start(config: SessionLaunchConfig) async throws
    func send(prompt: String) async throws
    func stop() async
    func restart(config: SessionLaunchConfig) async throws
}

// MARK: - Implementation (Phase 4: ACP preferred + streaming-json fallback)

/// `SessionRuntime` with ACP primary transport and streaming-json fallback.
///
/// Phase 4 behavior:
/// - `preferACP == true`: try `ACPClient.start` (spawn + initialize + session/new).
///   On failure → fall back once to `StreamingJSONClient`, emit `.transport(.streamingJson)`
///   and a non-fatal `.warning`.
/// - `preferACP == false`: bind streaming-json only (Phase 3 path).
/// - Each fallback `send` spawns a new one-shot `grok -p …` process.
/// - ACP `send` reuses the long-lived `grok agent stdio` session.
/// - `send` while busy throws `BridgeError.busy`.
public final class SessionRuntime: SessionRuntimeProtocol, @unchecked Sendable {
    public let events: AsyncStream<StreamEvent>

    private let continuation: AsyncStream<StreamEvent>.Continuation
    private let streamingClient: StreamingJSONClient
    private let acpClient: ACPClient
    private let lock = SessionRuntimeLock()

    private var config: SessionLaunchConfig?
    private var started = false
    private var _isBusy = false
    private var activeTask: Task<Void, Never>?
    /// Active transport after `start` (drives `send` routing).
    private var transport: TransportKind = .streamingJson
    private var acpReady = false

    public var isBusy: Bool {
        lock.withLock { _isBusy }
    }

    public init(runner: ProcessRunner = ProcessRunner()) {
        self.streamingClient = StreamingJSONClient(runner: runner)
        self.acpClient = ACPClient(runner: runner)
        var cont: AsyncStream<StreamEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    public init(client: StreamingJSONClient) {
        self.streamingClient = client
        self.acpClient = ACPClient()
        var cont: AsyncStream<StreamEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    /// Test / DI hook with explicit clients.
    public init(streamingClient: StreamingJSONClient, acpClient: ACPClient) {
        self.streamingClient = streamingClient
        self.acpClient = acpClient
        var cont: AsyncStream<StreamEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    // MARK: SessionRuntimeProtocol

    public func start(config: SessionLaunchConfig) async throws {
        // Tear down any previous ACP session before rebinding.
        acpClient.stop()

        lock.withLock {
            self.config = config
            self.started = true
            self.acpReady = false
            self.transport = .streamingJson
        }

        if config.preferACP {
            do {
                try await acpClient.start(config: config)
                lock.withLock {
                    self.transport = .acp
                    self.acpReady = true
                }
                continuation.yield(.transport(.acp))
            } catch {
                // Automatic one-shot fallback (component-design §2.5).
                lock.withLock {
                    self.transport = .streamingJson
                    self.acpReady = false
                }
                continuation.yield(.transport(.streamingJson))
                let detail: String
                if let localized = (error as? LocalizedError)?.errorDescription {
                    detail = localized
                } else {
                    detail = String(describing: error)
                }
                continuation.yield(
                    .warning(
                        "Using limited fallback mode (ACP unavailable: \(detail))"
                    )
                )
            }
        } else {
            continuation.yield(.transport(.streamingJson))
        }
    }

    public func send(prompt: String) async throws {
        let snapshot: (config: SessionLaunchConfig, useACP: Bool) = try lock.withLock {
            guard started, let config else {
                throw BridgeError.processFailed(detail: "Session not started")
            }
            if _isBusy {
                throw BridgeError.busy
            }
            _isBusy = true
            return (config, acpReady && transport == .acp)
        }

        continuation.yield(.turnStarted)

        let task: Task<Void, Never>
        if snapshot.useACP {
            task = Task { [acpClient, continuation] in
                await Self.pump(
                    stream: acpClient.stream(prompt: prompt),
                    into: continuation
                )
            }
        } else {
            let launchConfig = snapshot.config
            task = Task { [streamingClient, continuation] in
                await Self.pump(
                    stream: streamingClient.stream(prompt: prompt, config: launchConfig),
                    into: continuation
                )
            }
        }

        lock.withLock { activeTask = task }

        await task.value

        lock.withLock {
            if activeTask == task {
                activeTask = nil
            }
            _isBusy = false
        }
    }

    public func stop() async {
        let task: Task<Void, Never>? = lock.withLock {
            let t = activeTask
            activeTask = nil
            return t
        }

        task?.cancel()
        await task?.value

        // Stop long-lived ACP process; fallback has no persistent process.
        acpClient.stop()

        lock.withLock {
            _isBusy = false
            acpReady = false
        }
    }

    public func restart(config: SessionLaunchConfig) async throws {
        await stop()
        try await start(config: config)
    }

    deinit {
        activeTask?.cancel()
        acpClient.stop()
        continuation.finish()
    }

    // MARK: - Stream pump

    /// Shared pump for ACP and streaming-json `AsyncThrowingStream`s.
    /// Synthesizes `.turnComplete` if the stream ends without one (cancel or clean exit).
    private static func pump(
        stream: AsyncThrowingStream<StreamEvent, Error>,
        into continuation: AsyncStream<StreamEvent>.Continuation
    ) async {
        var sawTurnComplete = false
        do {
            for try await event in stream {
                if Task.isCancelled { break }
                if event == .turnComplete {
                    sawTurnComplete = true
                }
                continuation.yield(event)
            }

            if Task.isCancelled {
                if !sawTurnComplete {
                    continuation.yield(.turnComplete)
                }
            } else if !sawTurnComplete {
                // Process ended without turnComplete — close the turn for UI.
                continuation.yield(.turnComplete)
            }
        } catch is CancellationError {
            if !sawTurnComplete {
                continuation.yield(.turnComplete)
            }
        } catch {
            let message: String
            if let bridge = error as? BridgeError {
                message = bridge.errorDescription ?? String(describing: bridge)
            } else if let acp = error as? ACPError {
                message = acp.errorDescription ?? String(describing: acp)
            } else {
                message = String(describing: error)
            }
            continuation.yield(.failed(message))
        }
    }
}

// MARK: - Lock

/// Thin unfair-lock wrapper safe to call from async contexts (Swift 6–friendly).
private final class SessionRuntimeLock: @unchecked Sendable {
    private var unfair = os_unfair_lock_s()

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        os_unfair_lock_lock(&unfair)
        defer { os_unfair_lock_unlock(&unfair) }
        return try body()
    }
}

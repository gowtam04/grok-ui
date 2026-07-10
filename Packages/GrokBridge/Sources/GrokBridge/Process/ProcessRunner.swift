import Foundation

/// Spawns a local process with an explicit executable URL and streams line events.
///
/// Behavioral contract (component-design §2.2):
/// - Uses `configuration.executableURL` only (never PATH resolution).
/// - Splits stdout/stderr into lines → `ProcessEvent.stdoutLine` / `.stderrLine`.
/// - Emits `.exited(code:)` when the child terminates.
/// - Terminates / kills the child when the consuming task is cancelled.
/// - Spawn is **lazy**: the child starts on the first pull from the returned stream so
///   constructing the stream without iterating (unit smoke) never touches the binary.
///
/// Interactive mode (`runInteractive`) adds a stdin writer for long-lived ACP stdio
/// sessions without changing the fire-and-forget `run` contract used by streaming-json.
public struct ProcessRunner: Sendable {
    public init() {}

    /// Runs `configuration` (stdin closed / null device) and yields line events then exit.
    public func run(
        _ configuration: ProcessConfiguration
    ) -> AsyncThrowingStream<ProcessEvent, Error> {
        let source = LazyProcessEventSource(configuration: configuration, stdinMode: .nullDevice)
        return AsyncThrowingStream {
            try await source.next()
        }
    }

    /// Runs `configuration` with a writable stdin pipe for bidirectional protocols (ACP).
    ///
    /// The child starts immediately (not on first event pull) so callers can write
    /// requests before consuming stdout. Events still stream via `events`.
    public func runInteractive(
        _ configuration: ProcessConfiguration
    ) -> InteractiveProcess {
        InteractiveProcess(configuration: configuration)
    }
}

// MARK: - InteractiveProcess

/// Bidirectional child process: line events + `write(line:)` to stdin.
///
/// Used by `JSONRPCConnection` for `grok agent stdio`. Callers must retain this
/// handle for the lifetime of the session; deinit terminates the child.
public final class InteractiveProcess: @unchecked Sendable {
    private let source: LazyProcessEventSource

    /// Line-oriented stdout/stderr events and terminal exit.
    public let events: AsyncThrowingStream<ProcessEvent, Error>

    fileprivate init(configuration: ProcessConfiguration) {
        let source = LazyProcessEventSource(configuration: configuration, stdinMode: .pipe)
        self.source = source
        self.events = AsyncThrowingStream {
            try await source.next()
        }
        // Start immediately so stdin is available for writes.
        source.startEagerly()
    }

    /// Write one NDJSON (or plain) line plus trailing newline to stdin.
    ///
    /// - Parameter line: Line content **without** trailing `\n` (appended here).
    public func write(line: String) throws {
        try source.write(line: line)
    }

    /// Close stdin (EOF to the child). Further writes throw.
    public func closeStdin() throws {
        try source.closeStdin()
    }

    /// Terminate the child (SIGTERM, then SIGKILL after grace).
    public func terminate() {
        source.cancel()
    }

    deinit {
        source.cancel()
    }
}

// MARK: - Lock

/// Thin unfair-lock wrapper safe to call from async contexts (Swift 6–friendly).
private final class UnfairLock: @unchecked Sendable {
    private var unfair = os_unfair_lock_s()

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        os_unfair_lock_lock(&unfair)
        defer { os_unfair_lock_unlock(&unfair) }
        return try body()
    }
}

// MARK: - Stdin mode

private enum StdinMode {
    case nullDevice
    case pipe
}

// MARK: - Lazy source

/// Starts the child on first `next()` (or eagerly for interactive); subsequent calls
/// drain an internal event queue. Optional stdin pipe for interactive mode.
private final class LazyProcessEventSource: @unchecked Sendable {
    private let configuration: ProcessConfiguration
    private let stdinMode: StdinMode
    private let lock = UnfairLock()

    private var started = false
    private var finished = false
    private var pending: [Result<ProcessEvent, Error>] = []
    private var waiters: [CheckedContinuation<Result<ProcessEvent, Error>?, Never>] = []
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var cancelled = false

    init(configuration: ProcessConfiguration, stdinMode: StdinMode) {
        self.configuration = configuration
        self.stdinMode = stdinMode
    }

    func startEagerly() {
        startIfNeeded()
    }

    func next() async throws -> ProcessEvent? {
        try await withTaskCancellationHandler {
            try await self.dequeue()
        } onCancel: {
            self.cancel()
        }
    }

    func write(line: String) throws {
        let handle: FileHandle = try lock.withLock {
            if cancelled {
                throw BridgeError.processFailed(detail: "Process cancelled; cannot write stdin")
            }
            guard let stdinHandle else {
                throw BridgeError.processFailed(detail: "Process stdin not available")
            }
            return stdinHandle
        }

        var data = Data(line.utf8)
        data.append(0x0A) // newline
        do {
            try handle.write(contentsOf: data)
        } catch {
            throw BridgeError.processFailed(
                detail: "Failed to write stdin: \(error.localizedDescription)"
            )
        }
    }

    func closeStdin() throws {
        let handle: FileHandle? = lock.withLock {
            let h = stdinHandle
            stdinHandle = nil
            return h
        }
        try handle?.close()
    }

    private func dequeue() async throws -> ProcessEvent? {
        try Task.checkCancellation()
        startIfNeeded()

        let result: Result<ProcessEvent, Error>? = await withCheckedContinuation { cont in
            let immediate: Result<ProcessEvent, Error>?? = lock.withLock {
                if !pending.isEmpty {
                    return pending.removeFirst()
                }
                if finished {
                    return .some(nil)
                }
                waiters.append(cont)
                return nil // signal: waiter registered
            }

            if let boxed = immediate {
                // boxed is Result? — .some(nil) means finished; .some(result) means event
                cont.resume(returning: boxed)
            }
            // else: cont already stored in waiters
        }

        try Task.checkCancellation()

        guard let result else { return nil }
        switch result {
        case .success(let event):
            return event
        case .failure(let error):
            throw error
        }
    }

    private func startIfNeeded() {
        let shouldStart: Bool = lock.withLock {
            if started || cancelled { return false }
            started = true
            return true
        }
        guard shouldStart else { return }

        Task { [weak self] in
            await self?.runProcess()
        }
    }

    private func runProcess() async {
        let process = Process()
        process.executableURL = configuration.executableURL
        process.arguments = configuration.arguments
        if let cwd = configuration.currentDirectoryURL {
            process.currentDirectoryURL = cwd
        }
        if let environment = configuration.environment {
            process.environment = environment
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdinPipe: Pipe?
        switch stdinMode {
        case .nullDevice:
            process.standardInput = FileHandle.nullDevice
            stdinPipe = nil
        case .pipe:
            let pipe = Pipe()
            process.standardInput = pipe
            stdinPipe = pipe
        }

        let shouldAbort: Bool = lock.withLock {
            if cancelled { return true }
            self.process = process
            if let stdinPipe {
                self.stdinHandle = stdinPipe.fileHandleForWriting
            }
            return false
        }
        if shouldAbort {
            finish()
            return
        }

        do {
            try process.run()
        } catch {
            emit(
                .failure(
                    BridgeError.processFailed(
                        detail: "Failed to launch \(configuration.executableURL.path): \(error.localizedDescription)"
                    )
                )
            )
            finish()
            return
        }

        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in
                self?.readLines(from: stdoutPipe.fileHandleForReading, kind: .stdout)
            }
            group.addTask { [weak self] in
                self?.readLines(from: stderrPipe.fileHandleForReading, kind: .stderr)
            }
            group.addTask {
                await Self.waitForExit(process)
            }
            await group.waitForAll()
        }

        // Drop stdin handle so further writes fail cleanly.
        lock.withLock { stdinHandle = nil }

        let wasCancelled: Bool = lock.withLock { cancelled }
        if !wasCancelled {
            emit(.success(.exited(code: process.terminationStatus)))
        }
        finish()
    }

    private enum PipeKind {
        case stdout
        case stderr
    }

    private func readLines(from handle: FileHandle, kind: PipeKind) {
        var buffer = Data()
        while true {
            if lock.withLock({ cancelled }) { break }

            let chunk: Data
            do {
                if let data = try handle.read(upToCount: 16_384) {
                    chunk = data
                } else {
                    chunk = Data()
                }
            } catch {
                break
            }
            if chunk.isEmpty { break }

            buffer.append(chunk)
            while let range = buffer.range(of: Data([0x0A])) {
                let lineData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                let line = Self.decodeLine(lineData)
                switch kind {
                case .stdout:
                    emit(.success(.stdoutLine(line)))
                case .stderr:
                    emit(.success(.stderrLine(line)))
                }
            }
        }

        if !buffer.isEmpty {
            let line = Self.decodeLine(buffer)
            if !line.isEmpty {
                switch kind {
                case .stdout:
                    emit(.success(.stdoutLine(line)))
                case .stderr:
                    emit(.success(.stderrLine(line)))
                }
            }
        }
    }

    private static func decodeLine(_ data: Data) -> String {
        var s = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if s.hasSuffix("\r") {
            s.removeLast()
        }
        return s
    }

    private static func waitForExit(_ process: Process) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let once = UnfairLock()
            var resumed = false
            let resumeOnce = {
                let should: Bool = once.withLock {
                    if resumed { return false }
                    resumed = true
                    return true
                }
                if should { cont.resume() }
            }

            process.terminationHandler = { _ in
                resumeOnce()
            }
            if !process.isRunning {
                resumeOnce()
            }
        }
    }

    private func emit(_ result: Result<ProcessEvent, Error>) {
        let waiter: CheckedContinuation<Result<ProcessEvent, Error>?, Never>? = lock.withLock {
            if cancelled { return nil }
            if let first = waiters.first {
                waiters.removeFirst()
                return first
            }
            pending.append(result)
            return nil
        }
        waiter?.resume(returning: result)
    }

    private func finish() {
        let remaining: [CheckedContinuation<Result<ProcessEvent, Error>?, Never>] = lock.withLock {
            finished = true
            let r = waiters
            waiters.removeAll()
            return r
        }
        for waiter in remaining {
            waiter.resume(returning: nil)
        }
    }

    func cancel() {
        let snapshot: (
            process: Process?,
            waiters: [CheckedContinuation<Result<ProcessEvent, Error>?, Never>],
            stdin: FileHandle?
        ) = lock.withLock {
            cancelled = true
            finished = true
            let p = process
            let w = waiters
            waiters.removeAll()
            let s = stdinHandle
            stdinHandle = nil
            return (p, w, s)
        }

        try? snapshot.stdin?.close()
        for waiter in snapshot.waiters {
            waiter.resume(returning: nil)
        }
        Self.terminate(snapshot.process)
    }

    private static func terminate(_ process: Process?) {
        guard let process, process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            if process.isRunning {
                kill(pid, SIGKILL)
            }
        }
    }
}

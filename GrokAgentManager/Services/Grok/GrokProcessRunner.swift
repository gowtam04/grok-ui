import Foundation

struct ProcessResult {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

enum GrokProcessRunnerError: Error, Equatable {
    case timedOut(seconds: TimeInterval)
    case launchFailed(String)
    case nonZeroExit(code: Int32, stderr: String)
}

actor GrokProcessRunner {
    static let defaultTimeoutSeconds: TimeInterval = 30

    private let grokURL: URL
    private let debugLogging: Bool
    private let timeoutSeconds: TimeInterval

    init(
        grokURL: URL,
        debugLogging: Bool = false,
        timeoutSeconds: TimeInterval = GrokProcessRunner.defaultTimeoutSeconds
    ) {
        self.grokURL = grokURL
        self.debugLogging = debugLogging
        self.timeoutSeconds = timeoutSeconds
    }

    func run(arguments: [String], cwd: URL? = nil) async throws -> ProcessResult {
        try await runProcess(arguments: arguments, cwd: cwd).result
    }

    nonisolated func runStreaming(arguments: [String], cwd: URL? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let runner = self
                    let loggingEnabled = await runner.isDebugLoggingEnabled
                    let handle = try await runner.startStreamingProcess(
                        arguments: arguments,
                        cwd: cwd,
                        onLine: { line in
                            continuation.yield(line)
                        }
                    )
                    try await handle.waitForExit(
                        debugLogging: loggingEnabled,
                        stderrHandle: handle.stderrHandle
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Private

    private struct ProcessHandle {
        let process: Process
        let result: ProcessResult
    }

    private var isDebugLoggingEnabled: Bool {
        debugLogging
    }

    private struct StreamingProcessHandle {
        let process: Process
        let stdoutHandle: FileHandle
        let stderrHandle: FileHandle
        let drainRemainingOutput: () -> Void
        let flushRemainingLine: () -> Void

        func waitForExit(debugLogging: Bool, stderrHandle: FileHandle) async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let lock = NSLock()
                var resumed = false

                func resumeOnce(with result: Result<Void, Error>) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(with: result)
                }

                process.terminationHandler = { proc in
                    stdoutHandle.readabilityHandler = nil
                    drainRemainingOutput()
                    flushRemainingLine()
                    let stderrData = stderrHandle.readDataToEndOfFile()
                    let stderr = String(data: stderrData, encoding: .utf8) ?? ""

                    if debugLogging {
                        print("[GrokProcessRunner] stream exit=\(proc.terminationStatus)")
                        if !stderr.isEmpty { print("[GrokProcessRunner] stderr:\n\(stderr)") }
                    }

                    if proc.terminationStatus == 0 {
                        resumeOnce(with: .success(()))
                    } else {
                        resumeOnce(with: .failure(
                            GrokProcessRunnerError.nonZeroExit(code: proc.terminationStatus, stderr: stderr)
                        ))
                    }
                }
            }
        }
    }

    private func runProcess(arguments: [String], cwd: URL?) async throws -> ProcessHandle {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = grokURL
            process.arguments = arguments

            if let cwd {
                process.currentDirectoryURL = cwd
            }

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let lock = NSLock()
            var resumed = false

            func resumeOnce(with result: Result<ProcessHandle, Error>) {
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(with: result)
            }

            let timeoutTask = Task {
                try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                if process.isRunning {
                    process.terminate()
                }
                resumeOnce(with: .failure(GrokProcessRunnerError.timedOut(seconds: timeoutSeconds)))
            }

            process.terminationHandler = { proc in
                timeoutTask.cancel()

                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

                let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: stderrData, encoding: .utf8) ?? ""

                if self.debugLogging {
                    print("[GrokProcessRunner] \(proc.executableURL?.path ?? "grok") \(arguments.joined(separator: " "))")
                    print("[GrokProcessRunner] exit=\(proc.terminationStatus)")
                    if !stdout.isEmpty { print("[GrokProcessRunner] stdout:\n\(stdout)") }
                    if !stderr.isEmpty { print("[GrokProcessRunner] stderr:\n\(stderr)") }
                }

                resumeOnce(with: .success(ProcessHandle(
                    process: proc,
                    result: ProcessResult(
                        exitCode: proc.terminationStatus,
                        stdout: stdout,
                        stderr: stderr
                    )
                )))
            }

            do {
                try process.run()
            } catch {
                timeoutTask.cancel()
                resumeOnce(with: .failure(GrokProcessRunnerError.launchFailed(error.localizedDescription)))
            }
        }
    }

    private func startStreamingProcess(
        arguments: [String],
        cwd: URL?,
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> StreamingProcessHandle {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = grokURL
            process.arguments = arguments

            if let cwd {
                process.currentDirectoryURL = cwd
            }

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let stdoutHandle = stdoutPipe.fileHandleForReading
            var lineBuffer = ""
            var didFlushRemainingLine = false

            func flushRemainingLine() {
                guard !didFlushRemainingLine else { return }
                didFlushRemainingLine = true
                let remaining = lineBuffer
                lineBuffer = ""
                guard !remaining.isEmpty else { return }
                onLine(remaining)
            }

            func drainRemainingOutput() {
                let data = stdoutHandle.readDataToEndOfFile()
                guard let chunk = String(data: data, encoding: .utf8), !chunk.isEmpty else {
                    return
                }

                lineBuffer.append(chunk)
                while let newlineIndex = lineBuffer.firstIndex(of: "\n") {
                    let line = String(lineBuffer[..<newlineIndex])
                    lineBuffer = String(lineBuffer[lineBuffer.index(after: newlineIndex)...])
                    onLine(line)
                }
            }

            stdoutHandle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    flushRemainingLine()
                    return
                }

                guard let chunk = String(data: data, encoding: .utf8) else { return }
                lineBuffer.append(chunk)

                while let newlineIndex = lineBuffer.firstIndex(of: "\n") {
                    let line = String(lineBuffer[..<newlineIndex])
                    lineBuffer = String(lineBuffer[lineBuffer.index(after: newlineIndex)...])
                    onLine(line)
                }
            }

            let lock = NSLock()
            var resumed = false

            func resumeOnce(with result: Result<StreamingProcessHandle, Error>) {
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(with: result)
            }

            do {
                try process.run()
                resumeOnce(with: .success(StreamingProcessHandle(
                    process: process,
                    stdoutHandle: stdoutHandle,
                    stderrHandle: stderrPipe.fileHandleForReading,
                    drainRemainingOutput: drainRemainingOutput,
                    flushRemainingLine: flushRemainingLine
                )))
            } catch {
                stdoutHandle.readabilityHandler = nil
                resumeOnce(with: .failure(GrokProcessRunnerError.launchFailed(error.localizedDescription)))
            }
        }
    }
}
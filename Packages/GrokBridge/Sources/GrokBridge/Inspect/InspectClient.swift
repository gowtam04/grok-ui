import Foundation

// MARK: - Protocol

/// Runs `grok inspect --json` and returns a typed snapshot (component-design §2.7).
public protocol InspectClientProtocol: Sendable {
    /// Inspect configuration for `cwd` (optional process working directory).
    ///
    /// - Parameter cwd: Absolute directory for `Process.currentDirectoryURL`.
    ///   When nil, inherits the app process cwd.
    func inspect(cwd: String?) async throws -> GrokInspectSnapshot
}

// MARK: - Implementation

/// Spawns `grok inspect --json` via `ProcessRunner` and parses stdout JSON.
public struct InspectClient: InspectClientProtocol {
    private let grokPath: String
    private let runner: ProcessRunner

    public init(grokPath: String, runner: ProcessRunner = ProcessRunner()) {
        self.grokPath = grokPath
        self.runner = runner
    }

    public func inspect(cwd: String?) async throws -> GrokInspectSnapshot {
        let executableURL = URL(fileURLWithPath: grokPath)
        var directoryURL: URL?
        if let cwd {
            let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                directoryURL = URL(fileURLWithPath: trimmed, isDirectory: true)
            }
        }

        let config = ProcessConfiguration(
            executableURL: executableURL,
            arguments: ["inspect", "--json"],
            currentDirectoryURL: directoryURL
        )

        let capture: ProcessCapture
        do {
            capture = try await Self.runCapture(config: config, runner: runner)
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError.inspectFailed(detail: String(describing: error))
        }

        guard ProcessExitInterpretation.isSuccess(capture.exitCode) else {
            let stderr = capture.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = stderr.isEmpty
                ? "exit \(capture.exitCode)"
                : "exit \(capture.exitCode): \(stderr)"
            throw BridgeError.inspectFailed(detail: detail)
        }

        let stdout = capture.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stdout.isEmpty else {
            throw BridgeError.inspectFailed(detail: "empty stdout from grok inspect --json")
        }

        do {
            return try GrokInspectSnapshot.parse(jsonString: stdout)
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError.inspectFailed(detail: String(describing: error))
        }
    }

    // MARK: - Process helpers

    /// Collect stdout/stderr lines and exit code from a one-shot process.
    static func runCapture(
        config: ProcessConfiguration,
        runner: ProcessRunner
    ) async throws -> ProcessCapture {
        var stdout: [String] = []
        var stderr: [String] = []
        var exitCode: Int32?

        for try await event in runner.run(config) {
            switch event {
            case .stdoutLine(let line):
                stdout.append(line)
            case .stderrLine(let line):
                stderr.append(line)
            case .exited(let code):
                exitCode = code
            }
        }

        guard let code = exitCode else {
            throw BridgeError.processFailed(detail: "process ended without exit code")
        }

        return ProcessCapture(
            stdout: stdout.joined(separator: "\n"),
            stderr: stderr.joined(separator: "\n"),
            exitCode: code
        )
    }
}

// MARK: - Capture result

struct ProcessCapture: Equatable, Sendable {
    var stdout: String
    var stderr: String
    var exitCode: Int32
}

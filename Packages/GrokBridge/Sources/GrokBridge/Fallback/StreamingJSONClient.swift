import Foundation
import GrokDomain

/// One-shot headless chat via `grok -p … --output-format streaming-json`.
///
/// Each prompt is a new process invocation (no long-lived session). Maps stdout
/// NDJSON through `StreamingJSONEventMapper`. Non-zero exit becomes
/// `BridgeError.processFailed`.
public struct StreamingJSONClient: Sendable {
    private let runner: ProcessRunner

    public init(runner: ProcessRunner = ProcessRunner()) {
        self.runner = runner
    }

    /// Builds the process configuration for a fallback chat turn.
    ///
    /// Command pattern (api-design §3):
    /// `grok -p "<prompt>" --output-format streaming-json --cwd <cwd>
    ///   [--agent <name>] [--model <id>] [--always-approve]`
    public static func makeProcessConfiguration(
        prompt: String,
        config: SessionLaunchConfig
    ) -> ProcessConfiguration {
        var arguments: [String] = [
            "-p", prompt,
            "--output-format", "streaming-json",
            "--cwd", config.cwd,
        ]
        if let agentName = config.agentName, !agentName.isEmpty {
            arguments.append(contentsOf: ["--agent", agentName])
        }
        if let model = config.model, !model.isEmpty {
            arguments.append(contentsOf: ["--model", model])
        }
        if config.autoApproveTools {
            arguments.append("--always-approve")
        }

        return ProcessConfiguration(
            executableURL: URL(fileURLWithPath: config.grokPath),
            arguments: arguments
        )
    }

    /// Runs one fallback turn and yields mapped `StreamEvent`s from stdout lines.
    ///
    /// Does **not** emit `.turnStarted` (caller responsibility). Does **not**
    /// synthesize `.turnComplete` if the process exits without an `end` line —
    /// SessionRuntime does that when needed.
    public func stream(
        prompt: String,
        config: SessionLaunchConfig
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        let processConfig = Self.makeProcessConfiguration(prompt: prompt, config: config)
        let runner = self.runner

        return AsyncThrowingStream { continuation in
            let task = Task {
                var stderrLines: [String] = []
                var exitCode: Int32?

                do {
                    for try await event in runner.run(processConfig) {
                        try Task.checkCancellation()
                        switch event {
                        case .stdoutLine(let line):
                            if let mapped = StreamingJSONEventMapper.mapLine(line) {
                                continuation.yield(mapped)
                            }
                        case .stderrLine(let line):
                            stderrLines.append(line)
                        case .exited(let code):
                            exitCode = code
                        }
                    }

                    if Task.isCancelled {
                        continuation.finish()
                        return
                    }

                    if let code = exitCode, !ProcessExitInterpretation.isSuccess(code) {
                        let detail = stderrLines.joined(separator: "\n")
                        let message = detail.isEmpty
                            ? "grok exited with code \(code)"
                            : "exit \(code): \(detail)"
                        continuation.finish(throwing: BridgeError.processFailed(detail: message))
                        return
                    }

                    continuation.finish()
                } catch is CancellationError {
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
}

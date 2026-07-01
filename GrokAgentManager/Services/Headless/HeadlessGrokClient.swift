import Foundation

struct HeadlessGrokClient {
    let runner: GrokProcessRunner
    let autoApprove: Bool

    func stream(
        prompt: String,
        cwd: URL,
        agentName: String?,
        model: String
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        let arguments = buildArguments(
            prompt: prompt,
            cwd: cwd,
            agentName: agentName,
            model: model
        )

        return AsyncThrowingStream { continuation in
            let task = Task {
                var parser = StreamingJSONParser()

                do {
                    var sawTurnComplete = false

                    for try await line in runner.runStreaming(arguments: arguments, cwd: cwd) {
                        let events = parser.feed(line + "\n")
                        for event in events {
                            if case .turnComplete = event {
                                sawTurnComplete = true
                            }
                            continuation.yield(event)
                        }
                    }

                    for event in parser.flush() {
                        if case .turnComplete = event {
                            sawTurnComplete = true
                        }
                        continuation.yield(event)
                    }

                    if !sawTurnComplete {
                        continuation.yield(.turnComplete(stopReason: nil))
                    }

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

    func buildArguments(
        prompt: String,
        cwd: URL,
        agentName: String?,
        model: String
    ) -> [String] {
        var arguments = [
            "-p", prompt,
            "--cwd", cwd.path,
            "--output-format", "streaming-json",
            "--model", model,
        ]

        if let agentName, !agentName.isEmpty {
            arguments.append(contentsOf: ["--agent", agentName])
        }

        if autoApprove {
            arguments.append("--always-approve")
        }

        return arguments
    }
}
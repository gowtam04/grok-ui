import Foundation

final class HeadlessTransport: SessionTransport {
    private let runner: GrokProcessRunner
    private let autoApprove: Bool
    private var storedCWD: URL?
    private var storedAgentName: String?
    private var storedModel = "grok-build"
    private var promptTask: Task<Void, Never>?

    private(set) var grokSessionId: String?

    private var eventContinuation: AsyncStream<StreamEvent>.Continuation?
    let events: AsyncStream<StreamEvent>

    init(grokURL: URL, autoApprove: Bool = true, debugLogging: Bool = false) {
        self.runner = GrokProcessRunner(grokURL: grokURL, debugLogging: debugLogging)
        self.autoApprove = autoApprove

        var capturedContinuation: AsyncStream<StreamEvent>.Continuation?
        events = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        eventContinuation = capturedContinuation
    }

    func connect() async throws {}

    func createSession(cwd: URL, agentName: String?, model: String) async throws -> String {
        storedCWD = cwd
        storedAgentName = agentName
        storedModel = model

        let sessionID = UUID().uuidString
        grokSessionId = sessionID
        return sessionID
    }

    func loadSession(grokSessionId: String, cwd: URL) async throws {
        self.grokSessionId = grokSessionId
        storedCWD = cwd
    }

    func sendPrompt(_ text: String) async throws {
        guard let cwd = storedCWD else {
            throw SessionCoordinatorError.grokSessionNotAttached
        }

        promptTask?.cancel()

        let client = HeadlessGrokClient(runner: runner, autoApprove: autoApprove)
        let continuation = eventContinuation

        promptTask = Task {
            do {
                for try await event in client.stream(
                    prompt: text,
                    cwd: cwd,
                    agentName: storedAgentName,
                    model: storedModel
                ) {
                    if case .sessionId(let sessionId) = event {
                        grokSessionId = sessionId
                    }
                    continuation?.yield(event)
                }
            } catch let error as GrokProcessRunnerError {
                continuation?.yield(.error(mapProcessError(error)))
            } catch {
                continuation?.yield(.error(.connectionFailed(error.localizedDescription)))
            }
        }
    }

    func disconnect() {
        promptTask?.cancel()
        promptTask = nil
        grokSessionId = nil
        storedCWD = nil
        storedAgentName = nil
    }

    func shutdown() {
        promptTask?.cancel()
        promptTask = nil
        eventContinuation?.finish()
        eventContinuation = nil
        grokSessionId = nil
        storedCWD = nil
        storedAgentName = nil
    }

    private func mapProcessError(_ error: GrokProcessRunnerError) -> GrokIntegrationError {
        switch error {
        case .nonZeroExit(_, let stderr):
            let message = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .connectionFailed(message.isEmpty ? "process exited" : message)
        case .launchFailed(let message):
            return .connectionFailed(message)
        case .timedOut(let seconds):
            return .connectionFailed("timed out after \(Int(seconds))s")
        }
    }
}
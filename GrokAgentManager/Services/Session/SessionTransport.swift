import Foundation

protocol SessionTransport: AnyObject {
    var grokSessionId: String? { get }
    func connect() async throws
    func createSession(cwd: URL, agentName: String?, model: String) async throws -> String
    func loadSession(grokSessionId: String, cwd: URL) async throws
    func sendPrompt(_ text: String) async throws
    var events: AsyncStream<StreamEvent> { get }
    func disconnect()
}

/// Fallback transport used when the grok binary is unavailable.
final class UnavailableTransport: SessionTransport {
    private(set) var grokSessionId: String?

    private var eventContinuation: AsyncStream<StreamEvent>.Continuation?
    let events: AsyncStream<StreamEvent>

    init() {
        var capturedContinuation: AsyncStream<StreamEvent>.Continuation?
        events = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        eventContinuation = capturedContinuation
    }

    func connect() async throws {}

    func createSession(cwd: URL, agentName: String?, model: String) async throws -> String {
        throw SessionCoordinatorError.noActiveSession
    }

    func loadSession(grokSessionId: String, cwd: URL) async throws {}

    func sendPrompt(_ text: String) async throws {
        throw SessionCoordinatorError.noActiveSession
    }

    func disconnect() {
        eventContinuation?.finish()
        eventContinuation = nil
    }
}
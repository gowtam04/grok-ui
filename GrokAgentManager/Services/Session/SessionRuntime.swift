import Foundation

enum SessionAttachmentResult: Equatable {
    case attached(grokSessionId: String)
    case resumeFailed(message: String)
}

/// Reconnect logic for attaching a persisted `ChatSession` to a live `SessionTransport`.
@MainActor
enum SessionRuntime {
    static func attachmentStrategy(for session: ChatSession) -> SessionAttachmentStrategy {
        if let grokSessionId = session.grokSessionId, !grokSessionId.isEmpty {
            return .resume(grokSessionId: grokSessionId)
        }
        return .createNew
    }

    static func attach(
        to session: ChatSession,
        cwd: URL,
        transport: SessionTransport
    ) async -> SessionAttachmentResult {
        switch attachmentStrategy(for: session) {
        case .resume(let grokSessionId):
            do {
                try await transport.loadSession(grokSessionId: grokSessionId, cwd: cwd)
                session.lastError = nil
                session.runtimeState = normalizedRuntimeState(for: session)
                return .attached(grokSessionId: grokSessionId)
            } catch {
                let message = userFacingMessage(for: error)
                session.runtimeState = .error
                session.lastError = message
                return .resumeFailed(message: message)
            }

        case .createNew:
            do {
                let grokSessionId = try await transport.createSession(
                    cwd: cwd,
                    agentName: session.agentName,
                    model: session.modelId
                )
                session.grokSessionId = grokSessionId
                session.lastError = nil
                session.runtimeState = normalizedRuntimeState(for: session)
                return .attached(grokSessionId: grokSessionId)
            } catch {
                let message = userFacingMessage(for: error)
                session.runtimeState = .error
                session.lastError = message
                return .resumeFailed(message: message)
            }
        }
    }

    static func startFresh(
        on session: ChatSession,
        cwd: URL,
        transport: SessionTransport
    ) async throws -> String {
        session.grokSessionId = nil
        session.lastError = nil

        let grokSessionId = try await transport.createSession(
            cwd: cwd,
            agentName: session.agentName,
            model: session.modelId
        )
        session.grokSessionId = grokSessionId
        session.runtimeState = normalizedRuntimeState(for: session)
        return grokSessionId
    }

    private static func normalizedRuntimeState(for session: ChatSession) -> SessionRuntimeState {
        switch session.runtimeState {
        case .error, .streaming:
            return session.isAgentLocked ? .idle : .draft
        case .draft where session.isAgentLocked:
            return .active
        default:
            return session.runtimeState
        }
    }

    private static func userFacingMessage(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        let message = error.localizedDescription
        return message.isEmpty ? "Could not resume session." : message
    }
}

enum SessionAttachmentStrategy: Equatable {
    case resume(grokSessionId: String)
    case createNew
}
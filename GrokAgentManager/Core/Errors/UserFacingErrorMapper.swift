import Foundation

enum UserFacingErrorMapper {
    struct MappedError: Equatable {
        let title: String
        let message: String
    }

    static func map(_ error: Error) -> MappedError {
        if let coordinatorError = error as? SessionCoordinatorError {
            switch coordinatorError {
            case .noActiveSession:
                return MappedError(
                    title: "No active session",
                    message: "Select a project folder before sending a message."
                )
            case .grokSessionNotAttached:
                return MappedError(
                    title: "Session not connected",
                    message: "Grok is not attached to this chat. Select the session again or use Restart Session."
                )
            case .invalidDefaultWorkingDirectory(let path):
                return MappedError(
                    title: "Invalid project folder",
                    message: "Default project folder does not exist or is not a directory: \(path). Update it in Settings."
                )
            case .agentNotFound(let name):
                return MappedError(
                    title: "Agent not found",
                    message: "Agent \"\(name)\" was not found. Choose a different profile or refresh the agent list."
                )
            }
        }

        if let acpError = error as? ACPClientError {
            switch acpError {
            case .notConnected:
                return MappedError(
                    title: "Not connected",
                    message: "Grok is not connected. Try restarting the session."
                )
            case .encodingFailed:
                return MappedError(
                    title: "Communication error",
                    message: "Could not send a request to Grok."
                )
            case .rpcError(let code, let message):
                let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
                return MappedError(
                    title: "Grok request failed",
                    message: detail.isEmpty ? "Request failed (code \(code))." : detail
                )
            case .processTerminated:
                return MappedError(
                    title: "Grok disconnected",
                    message: "The Grok process ended unexpectedly. Restart the session to continue."
                )
            case .invalidResponse:
                return MappedError(
                    title: "Unexpected response",
                    message: "Grok returned an invalid response."
                )
            }
        }

        if let transportError = error as? ACPTransportError {
            switch transportError {
            case .notInitialized:
                return MappedError(
                    title: "Not connected",
                    message: "Grok is not connected. Try restarting the session."
                )
            case .launchFailed(let message):
                return MappedError(
                    title: "Could not start Grok",
                    message: message
                )
            }
        }

        if let processError = error as? GrokProcessRunnerError {
            switch processError {
            case .timedOut(let seconds):
                return MappedError(
                    title: "Timed out",
                    message: "Grok timed out after \(Int(seconds)) seconds."
                )
            case .launchFailed(let message):
                return MappedError(
                    title: "Could not start Grok",
                    message: message
                )
            case .nonZeroExit(_, let stderr):
                let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return MappedError(
                    title: "Grok exited with an error",
                    message: trimmed.isEmpty ? "Grok exited with an error." : trimmed
                )
            }
        }

        if let integrationError = error as? GrokIntegrationError {
            switch integrationError {
            case .malformedJSON:
                return MappedError(
                    title: "Connection error",
                    message: ChatViewModel.connectionErrorMessage
                )
            case .connectionFailed(let message):
                return MappedError(
                    title: "Connection lost",
                    message: message
                )
            }
        }

        return MappedError(
            title: "Something went wrong",
            message: error.localizedDescription
        )
    }

    static func message(for error: Error) -> String {
        let mapped = map(error)
        if mapped.title == "Something went wrong" {
            return mapped.message
        }
        return "\(mapped.title): \(mapped.message)"
    }
}
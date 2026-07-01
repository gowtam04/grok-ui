import Foundation
import Observation

@MainActor
@Observable
final class ChatViewModel {
    static let connectionErrorMessage = "Connection error"

    var inputText = ""
    var messages: [ChatMessageItem] = []
    var isStreaming = false
    var cwd: URL?

    private let grokAvailable: Bool
    var isAuthenticated = false
    var isAuthChecking = false
    private var errorBanner: ChatBanner?

    init(grokAvailable: Bool, cwd: URL?, isAuthenticated: Bool = false) {
        self.grokAvailable = grokAvailable
        self.cwd = cwd
        self.isAuthenticated = isAuthenticated
    }

    var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isStreaming
            && !isAuthChecking
            && !isResumeBlocked
            && !isConnectionBlocked
            && cwd != nil
            && grokAvailable
            && isAuthenticated
    }

    private var isResumeBlocked: Bool {
        if case .resumeFailed = errorBanner {
            return true
        }
        return false
    }

    private var isConnectionBlocked: Bool {
        if case .connectionLost = errorBanner {
            return true
        }
        return false
    }

    var banner: ChatBanner? {
        if !grokAvailable {
            return .grokNotFound
        }
        if !isAuthenticated && !isAuthChecking {
            return .notAuthenticated
        }
        return errorBanner
    }

    func updateAuth(isAuthenticated: Bool, isChecking: Bool) {
        self.isAuthenticated = isAuthenticated
        self.isAuthChecking = isChecking
    }

    func loadMessages(from persisted: [ChatMessage]) {
        messages = persisted.map(ChatMessageItem.init(from:))
        isStreaming = persisted.contains { $0.isStreaming }
        errorBanner = nil
    }

    func showResumeFailure(message: String) {
        errorBanner = .resumeFailed(message)
    }

    func clearResumeFailure() {
        if case .resumeFailed = errorBanner {
            errorBanner = nil
        }
    }

    func showConnectionLost(message: String) {
        finishStreaming()
        errorBanner = .connectionLost(message)
    }

    func clearConnectionLost() {
        if case .connectionLost = errorBanner {
            errorBanner = nil
        }
    }

    func send() async {
        guard canSend else { return }

        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        inputText = ""

        messages.append(ChatMessageItem(
            role: .user,
            content: trimmed,
            isStreaming: false
        ))
        messages.append(ChatMessageItem(
            role: .assistant,
            content: "",
            isStreaming: true
        ))
        isStreaming = true
    }

    func receiveStreamEvent(_ event: StreamEvent) {
        switch event {
        case .messageChunk(let chunk):
            appendToCurrentAssistantMessage(chunk)

        case .thoughtChunk, .sessionId, .toolCall, .toolCallUpdate, .plan:
            break

        case .turnComplete:
            finishStreaming()

        case .error(let integrationError):
            finishStreaming()
            switch integrationError {
            case .connectionFailed(let message):
                errorBanner = .connectionLost(message)
            case .malformedJSON:
                errorBanner = .error(Self.connectionErrorMessage)
            }
        }
    }

    private func appendToCurrentAssistantMessage(_ chunk: String) {
        guard let lastIndex = messages.indices.last,
              messages[lastIndex].role == .assistant else {
            return
        }
        messages[lastIndex].content += chunk
    }

    func showError(from error: Error) {
        errorBanner = .error(Self.userFriendlyMessage(for: error))
    }

    func abortPendingSend(restoreText: String? = nil) {
        finishStreaming()

        if let lastIndex = messages.indices.last,
           messages[lastIndex].role == .assistant,
           messages[lastIndex].content.isEmpty {
            messages.removeLast()
        }

        if let lastIndex = messages.indices.last,
           messages[lastIndex].role == .user {
            messages.removeLast()
        }

        if let restoreText {
            inputText = restoreText
        }
    }

    private func finishStreaming() {
        isStreaming = false
        if let lastIndex = messages.indices.last,
           messages[lastIndex].role == .assistant {
            messages[lastIndex].isStreaming = false
        }
    }

    private static func userFriendlyMessage(for error: Error) -> String {
        if let coordinatorError = error as? SessionCoordinatorError {
            switch coordinatorError {
            case .noActiveSession:
                return "Select a project folder before sending a message."
            case .invalidDefaultWorkingDirectory(let path):
                return "Default project folder does not exist or is not a directory: \(path). Update it in Settings."
            case .agentNotFound(let name):
                return "Agent \"\(name)\" was not found. Choose a different profile or refresh the agent list."
            }
        }

        if let processError = error as? GrokProcessRunnerError {
            switch processError {
            case .timedOut(let seconds):
                return "Grok timed out after \(Int(seconds)) seconds."
            case .launchFailed(let message):
                return "Could not start Grok: \(message)"
            case .nonZeroExit(_, let stderr):
                let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? "Grok exited with an error." : trimmed
            }
        }

        return error.localizedDescription
    }
}
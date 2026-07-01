import Foundation
import Observation

@MainActor
@Observable
final class ChatViewModel {
    static let connectionErrorMessage = "Connection error"

    var inputText = ""
    var messages: [ChatMessageItem] = []
    var isStreaming = false
    /// Bumped on each streamed chunk so SwiftUI reliably redraws message content.
    var streamRevision = 0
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

    /// Blocking states shown as top banners (grok missing, auth required).
    var blockingBanner: ChatBanner? {
        if !grokAvailable {
            return .grokNotFound
        }
        if !isAuthenticated && !isAuthChecking {
            return .notAuthenticated
        }
        return nil
    }

    /// Runtime errors shown as dismissible toasts.
    var toastBanner: ChatBanner? {
        errorBanner
    }

    var toastTitle: String {
        guard let toastBanner else { return "" }
        switch toastBanner {
        case .error(let message):
            return toastMessageParts(message).title
        case .resumeFailed:
            return "Could not resume session"
        case .connectionLost:
            return "Grok process disconnected"
        default:
            return "Something went wrong"
        }
    }

    var toastMessage: String {
        guard let toastBanner else { return "" }
        switch toastBanner {
        case .error(let message):
            return toastMessageParts(message).message
        case .resumeFailed(let message), .connectionLost(let message):
            return message
        default:
            return ""
        }
    }

    var banner: ChatBanner? {
        blockingBanner ?? toastBanner
    }

    func updateAuth(isAuthenticated: Bool, isChecking: Bool) {
        self.isAuthenticated = isAuthenticated
        self.isAuthChecking = isChecking
    }

    func loadMessages(from persisted: [ChatMessage], clearingErrors: Bool = true) {
        messages = persisted.map(ChatMessageItem.init(from:))
        isStreaming = persisted.contains { $0.isStreaming }
        if clearingErrors {
            errorBanner = nil
        }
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
        var updated = messages[lastIndex]
        updated.content += chunk
        messages[lastIndex] = updated
        streamRevision += 1
    }

    func showError(from error: Error) {
        errorBanner = .error(UserFacingErrorMapper.message(for: error))
    }

    func dismissToast() {
        errorBanner = nil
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
            var updated = messages[lastIndex]
            updated.isStreaming = false
            messages[lastIndex] = updated
            streamRevision += 1
        }
    }

    private func toastMessageParts(_ message: String) -> (title: String, message: String) {
        if let colonIndex = message.firstIndex(of: ":") {
            let title = String(message[..<colonIndex]).trimmingCharacters(in: .whitespaces)
            let detail = String(message[message.index(after: colonIndex)...])
                .trimmingCharacters(in: .whitespaces)
            if !title.isEmpty, !detail.isEmpty {
                return (title, detail)
            }
        }
        return ("Something went wrong", message)
    }
}
import Foundation
import Observation

@MainActor
@Observable
final class SessionCoordinator {
    var activeSession: ChatSession?
    var cwd: URL?
    var selectedAgentName: String?
    var liveThought = ""

    private let chatViewModel: ChatViewModel
    private let sessionStore: SessionStore
    private let transport: SessionTransport
    private let debugLogging: Bool
    private nonisolated(unsafe) var eventTask: Task<Void, Never>?
    private var streamingAssistantMessage: ChatMessage?

    init(
        chatViewModel: ChatViewModel,
        sessionStore: SessionStore,
        transport: SessionTransport,
        debugLogging: Bool = false
    ) {
        self.chatViewModel = chatViewModel
        self.sessionStore = sessionStore
        self.transport = transport
        self.debugLogging = debugLogging
        startEventConsumption()
    }

    deinit {
        eventTask?.cancel()
    }

    func selectSession(_ session: ChatSession) async throws {
        guard let resolvedSession = try sessionStore.fetch(id: session.id) else {
            throw SessionCoordinatorError.noActiveSession
        }

        transport.disconnect()

        if resetOrphanedStreamingState(on: resolvedSession) {
            try sessionStore.save()
        }

        activeSession = resolvedSession
        cwd = URL(fileURLWithPath: resolvedSession.cwdPath, isDirectory: true)
        selectedAgentName = resolvedSession.agentName
        chatViewModel.cwd = cwd
        chatViewModel.loadMessages(from: resolvedSession.sortedMessages)
        liveThought = ""
        streamingAssistantMessage = nil

        try await transport.connect()

        if let grokSessionId = resolvedSession.grokSessionId, let cwd {
            try await transport.loadSession(grokSessionId: grokSessionId, cwd: cwd)
        } else if let cwd {
            let grokSessionId = try await transport.createSession(
                cwd: cwd,
                agentName: resolvedSession.agentName,
                model: resolvedSession.modelId
            )
            resolvedSession.grokSessionId = grokSessionId
            try sessionStore.save()
        }
    }

    func createNewSession(cwd: URL, agent: String?, model: String) async throws {
        let session = try sessionStore.createSession(
            cwdPath: cwd.path,
            modelId: model,
            agentName: agent
        )
        try sessionStore.save()
        try await selectSession(session)
    }

    func sendMessage(_ text: String) async throws {
        guard let session = activeSession, cwd != nil else {
            throw SessionCoordinatorError.noActiveSession
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        let userMessage = try sessionStore.appendMessage(to: session, role: .user, content: trimmed)
        let assistantMessage = try sessionStore.appendMessage(
            to: session,
            role: .assistant,
            content: "",
            isStreaming: true
        )
        streamingAssistantMessage = assistantMessage

        autoTitleIfNeeded(session: session, userText: trimmed)
        applyFirstPromptState(to: session)

        chatViewModel.messages.append(ChatMessageItem(from: userMessage))
        chatViewModel.messages.append(ChatMessageItem(from: assistantMessage))
        chatViewModel.isStreaming = true
        chatViewModel.inputText = ""

        session.runtimeState = .streaming
        session.touchUpdatedAt()
        try sessionStore.save()

        try await transport.sendPrompt(text)
        captureGrokSessionId(from: transport, into: session)
    }

    private func startEventConsumption() {
        eventTask = Task { @MainActor in
            for await event in transport.events {
                handleEvent(event)
            }
        }
    }

    private func handleEvent(_ event: StreamEvent) {
        switch event {
        case .thoughtChunk(let chunk):
            liveThought += chunk
            chatViewModel.receiveStreamEvent(event)

        case .messageChunk(let chunk):
            if let assistantMessage = streamingAssistantMessage {
                assistantMessage.content += chunk
                activeSession?.touchUpdatedAt()
            }
            chatViewModel.receiveStreamEvent(event)

        case .sessionId(let sessionId):
            if let session = activeSession {
                session.grokSessionId = sessionId
                try? sessionStore.save()
            }

        case .turnComplete:
            if let assistantMessage = streamingAssistantMessage {
                assistantMessage.isStreaming = false
                streamingAssistantMessage = nil
            }
            activeSession?.runtimeState = .idle
            activeSession?.touchUpdatedAt()
            try? sessionStore.save()
            liveThought = ""
            chatViewModel.receiveStreamEvent(event)

        case .error(.malformedJSON(line: let line)):
            if debugLogging {
                print("[SessionCoordinator] malformed JSON line: \(line)")
            }
            finishStreamingWithError(message: ChatViewModel.connectionErrorMessage)
            chatViewModel.receiveStreamEvent(event)

        case .error(.connectionFailed(let message)):
            finishStreamingWithError(message: message)
            chatViewModel.receiveStreamEvent(event)

        default:
            chatViewModel.receiveStreamEvent(event)
        }
    }

    private func finishStreamingWithError(message: String) {
        if let assistantMessage = streamingAssistantMessage {
            assistantMessage.isStreaming = false
            streamingAssistantMessage = nil
        }
        activeSession?.runtimeState = .error
        activeSession?.lastError = message
        activeSession?.touchUpdatedAt()
        try? sessionStore.save()
        liveThought = ""
    }

    @discardableResult
    private func resetOrphanedStreamingState(on session: ChatSession) -> Bool {
        var didChange = false

        if session.runtimeState == .streaming {
            session.runtimeState = .idle
            didChange = true
        }

        for message in session.messages where message.isStreaming {
            message.isStreaming = false
            didChange = true
        }

        streamingAssistantMessage = nil
        chatViewModel.isStreaming = false
        liveThought = ""

        if didChange {
            session.touchUpdatedAt()
        }

        return didChange
    }

    private func autoTitleIfNeeded(session: ChatSession, userText: String) {
        let userMessageCount = session.messages.filter { $0.role == .user }.count
        guard userMessageCount == 1 else { return }

        let title = String(userText.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
        session.title = title.isEmpty ? "New Session" : title
    }

    private func applyFirstPromptState(to session: ChatSession) {
        if !session.isAgentLocked {
            session.isAgentLocked = true
            if session.runtimeState == .draft {
                session.runtimeState = .active
            }
        }
    }

    private func captureGrokSessionId(from transport: SessionTransport, into session: ChatSession) {
        guard let grokSessionId = transport.grokSessionId else { return }
        session.grokSessionId = grokSessionId
        try? sessionStore.save()
    }
}

extension SessionCoordinator {
    /// Prefers ACP stdio when enabled; falls back to headless streaming-json on init failure.
    static func makeTransport(grokURL: URL, settings: AppSettings) async -> SessionTransport {
        guard settings.useACP else {
            return HeadlessTransport(
                grokURL: grokURL,
                autoApprove: settings.autoApprove,
                debugLogging: settings.debugLogging
            )
        }

        let acpTransport = ACPTransport(
            grokURL: grokURL,
            model: settings.defaultModel,
            autoApprove: settings.autoApprove,
            debugLogging: settings.debugLogging
        )

        do {
            try await acpTransport.connect()
            return acpTransport
        } catch {
            acpTransport.shutdown()
            if settings.debugLogging {
                print("[SessionCoordinator] ACP init failed, falling back to headless: \(error)")
            }
            return HeadlessTransport(
                grokURL: grokURL,
                autoApprove: settings.autoApprove,
                debugLogging: settings.debugLogging
            )
        }
    }
}
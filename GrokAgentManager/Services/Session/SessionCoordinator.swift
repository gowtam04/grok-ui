import Foundation
import Observation

@MainActor
@Observable
final class SessionCoordinator {
    var activeSession: ChatSession?
    var cwd: URL?
    var selectedAgentName: String?
    var liveThought = ""
    var liveToolEvents: [ToolCallEvent] = []
    var livePlan: [PlanEntry] = []

    private let chatViewModel: ChatViewModel
    private let sessionStore: SessionStore
    private let transport: SessionTransport
    private weak var permissionHandler: ACPPermissionHandler?
    private let debugLogging: Bool
    private nonisolated(unsafe) var eventTask: Task<Void, Never>?
    private var streamingAssistantMessage: ChatMessage?
    private var currentTurnIndex = 0
    private var turnCompletionContinuation: CheckedContinuation<Void, Never>?
    private var turnDidCompleteBeforeWait = false
    private var streamingSaveTask: Task<Void, Never>?

    init(
        chatViewModel: ChatViewModel,
        sessionStore: SessionStore,
        transport: SessionTransport,
        permissionHandler: ACPPermissionHandler? = nil,
        debugLogging: Bool = false
    ) {
        self.chatViewModel = chatViewModel
        self.sessionStore = sessionStore
        self.transport = transport
        self.permissionHandler = permissionHandler
        self.debugLogging = debugLogging
        startEventConsumption()
    }

    deinit {
        eventTask?.cancel()
    }

    var isTransportAttached: Bool {
        transport.grokSessionId != nil
    }

    func ensureSessionLoaded(sessionID: UUID) async throws {
        if activeSession?.id == sessionID {
            if !isTransportAttached {
                try await ensureTransportAttached()
            }
            if shouldSyncViewModelMessagesFromSession() {
                syncViewModelMessagesFromSession()
            }
            return
        }

        guard let session = try sessionStore.fetch(id: sessionID) else {
            throw SessionCoordinatorError.noActiveSession
        }

        try await selectSession(session)
    }

    func selectSession(_ session: ChatSession) async throws {
        guard let resolvedSession = try sessionStore.fetch(id: session.id) else {
            throw SessionCoordinatorError.noActiveSession
        }

        disconnectTransport()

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
        reloadLiveActivity(from: resolvedSession)

        try await transport.connect()

        guard let cwd else { return }

        let attachmentResult = await SessionRuntime.attach(
            to: resolvedSession,
            cwd: cwd,
            transport: transport
        )

        switch attachmentResult {
        case .attached:
            chatViewModel.clearResumeFailure()
        case .resumeFailed(let message):
            chatViewModel.showResumeFailure(message: message)
        }

        try sessionStore.save()
    }

    func reconnectSession() async throws {
        guard let session = activeSession, let cwd else {
            throw SessionCoordinatorError.noActiveSession
        }

        disconnectTransport()
        chatViewModel.clearConnectionLost()

        try await transport.connect()

        let attachmentResult = await SessionRuntime.attach(
            to: session,
            cwd: cwd,
            transport: transport
        )

        switch attachmentResult {
        case .attached:
            chatViewModel.clearConnectionLost()
            chatViewModel.clearResumeFailure()
        case .resumeFailed(let message):
            chatViewModel.showResumeFailure(message: message)
        }

        try sessionStore.save()
    }

    func startFreshSession() async throws {
        guard let session = activeSession, let cwd else {
            throw SessionCoordinatorError.noActiveSession
        }

        try await transport.connect()
        _ = try await SessionRuntime.startFresh(on: session, cwd: cwd, transport: transport)
        chatViewModel.clearResumeFailure()
        try sessionStore.save()
    }

    func renameSession(_ session: ChatSession, title: String) throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        session.title = trimmed
        session.touchUpdatedAt()
        try sessionStore.save()
    }

    func deleteSession(_ session: ChatSession) throws {
        let wasActive = activeSession?.id == session.id

        if wasActive {
            clearActiveSessionState()
        }

        try sessionStore.delete(session)
        try sessionStore.save()
    }

    func deleteProject(cwdPath: String) throws {
        let deletedSessions = try sessionStore.deleteSessions(cwdPath: cwdPath)

        if let activeSession,
           deletedSessions.contains(where: { $0.id == activeSession.id }) {
            clearActiveSessionState()
        }

        try sessionStore.save()
    }

    func createNewSession(
        cwd: URL,
        agent: String?,
        model: String,
        knownAgentNames: Set<String>? = nil
    ) async throws {
        if let agent, !agent.isEmpty, let knownAgentNames, !knownAgentNames.contains(agent) {
            throw SessionCoordinatorError.agentNotFound(name: agent)
        }

        let session = try sessionStore.createSession(
            cwdPath: cwd.path,
            modelId: model,
            agentName: agent
        )
        try sessionStore.save()
        try await selectSession(session)
    }

    func updateAgentSelection(_ agentName: String?) throws {
        guard let session = activeSession, !session.isAgentLocked else { return }
        selectedAgentName = agentName
        session.agentName = agentName
        try sessionStore.save()
    }

    func updateModelSelection(_ model: String) throws {
        guard let session = activeSession, session.messages.isEmpty else { return }
        session.modelId = model
        try sessionStore.save()
    }

    var isModelLocked: Bool {
        guard let session = activeSession else { return false }
        return !session.messages.isEmpty
    }

    func sendMessage(_ text: String) async throws {
        guard let session = activeSession, cwd != nil else {
            throw SessionCoordinatorError.noActiveSession
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        let userMessage = try sessionStore.appendMessage(to: session, role: .user, content: trimmed)
        currentTurnIndex = userMessage.turnIndex
        resetLiveTurnActivity()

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

        if debugLogging {
            DebugLog.write(
                "sendMessage start session=\(session.id) messages=\(chatViewModel.messages.count)"
            )
        }

        turnDidCompleteBeforeWait = false

        do {
            try await ensureTransportAttached()
            try await transport.sendPrompt(text)
            captureGrokSessionId(from: transport, into: session)
            await waitForTurnCompletion()
        } catch {
            if debugLogging {
                print("[SessionCoordinator] sendPrompt failed: \(error)")
                DebugLog.write("sendPrompt failed: \(error)")
            }
            if shouldRollbackEmptyPendingTurn(for: error) {
                rollbackEmptyPendingTurnIfNeeded()
            }
            let message = UserFacingErrorMapper.message(for: error)
            finishStreamingWithError(message: message)
            chatViewModel.receiveStreamEvent(.turnComplete(stopReason: nil))
            chatViewModel.showError(from: error)
            resumeTurnCompletionWaiter()
        }

        if debugLogging {
            DebugLog.write(
                "sendMessage end session=\(session.id) messages=\(chatViewModel.messages.count) " +
                "assistant=\(chatViewModel.messages.last?.content.count ?? 0) chars"
            )
        }
    }

    func ensureTransportAttached() async throws {
        guard let session = activeSession, let cwd else {
            throw SessionCoordinatorError.noActiveSession
        }

        if isTransportAttached {
            return
        }

        try await transport.connect()

        let attachmentResult = await SessionRuntime.attach(
            to: session,
            cwd: cwd,
            transport: transport
        )

        switch attachmentResult {
        case .attached:
            chatViewModel.clearResumeFailure()
            try? sessionStore.save()
        case .resumeFailed(let message):
            chatViewModel.showResumeFailure(message: message)
            throw SessionCoordinatorError.grokSessionNotAttached
        }
    }

    private func shouldRollbackEmptyPendingTurn(for error: Error) -> Bool {
        guard let coordinatorError = error as? SessionCoordinatorError else {
            return false
        }
        switch coordinatorError {
        case .grokSessionNotAttached, .noActiveSession:
            return true
        default:
            return false
        }
    }

    private func rollbackEmptyPendingTurnIfNeeded() {
        guard let assistantMessage = streamingAssistantMessage,
              assistantMessage.content.isEmpty,
              let session = activeSession else {
            return
        }

        let userMessage = session.sortedMessages.last(where: {
            $0.role == .user && $0.turnIndex == assistantMessage.turnIndex
        })

        sessionStore.deleteMessage(assistantMessage, from: session)

        if let userMessage {
            sessionStore.deleteMessage(userMessage, from: session)
        }

        streamingAssistantMessage = nil

        if let lastIndex = chatViewModel.messages.indices.last,
           chatViewModel.messages[lastIndex].role == .assistant,
           chatViewModel.messages[lastIndex].content.isEmpty {
            chatViewModel.messages.removeLast()
        }

        if let lastIndex = chatViewModel.messages.indices.last,
           chatViewModel.messages[lastIndex].role == .user,
           userMessage != nil {
            chatViewModel.messages.removeLast()
        }

        try? sessionStore.save()
    }

    private func shouldSyncViewModelMessagesFromSession() -> Bool {
        guard !chatViewModel.isStreaming else { return false }
        guard let session = activeSession else { return false }

        if chatViewModel.messages.isEmpty {
            return !session.sortedMessages.isEmpty
        }

        let persisted = session.sortedMessages
        guard persisted.count == chatViewModel.messages.count else {
            return persisted.count > chatViewModel.messages.count
        }

        let viewModelAssistantLength = chatViewModel.messages.last(where: { $0.role == .assistant })?
            .content.count ?? 0
        let persistedAssistantLength = persisted.last(where: { $0.role == .assistant })?
            .content.count ?? 0

        return persistedAssistantLength > viewModelAssistantLength
    }

    private func syncViewModelMessagesFromSession() {
        guard let session = activeSession else { return }
        if debugLogging {
            DebugLog.write(
                "syncViewModelMessagesFromSession session=\(session.id) " +
                "persisted=\(session.sortedMessages.count) vm=\(chatViewModel.messages.count)"
            )
        }
        chatViewModel.loadMessages(from: session.sortedMessages, clearingErrors: false)
    }

    private func waitForTurnCompletion() async {
        if turnDidCompleteBeforeWait {
            turnDidCompleteBeforeWait = false
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            turnCompletionContinuation = continuation
        }
    }

    private func resumeTurnCompletionWaiter() {
        if let continuation = turnCompletionContinuation {
            continuation.resume()
            turnCompletionContinuation = nil
        } else {
            turnDidCompleteBeforeWait = true
        }
    }

    private func scheduleStreamingSave() {
        streamingSaveTask?.cancel()
        streamingSaveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            try? sessionStore.save()
        }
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
                scheduleStreamingSave()
            }
            chatViewModel.receiveStreamEvent(event)

        case .sessionId(let sessionId):
            if let session = activeSession {
                session.grokSessionId = sessionId
                try? sessionStore.save()
            }

        case .toolCall(let payload):
            handleToolCall(payload)

        case .toolCallUpdate(let payload):
            handleToolCallUpdate(payload)

        case .plan(let items):
            handlePlan(items)

        case .turnComplete:
            streamingSaveTask?.cancel()
            streamingSaveTask = nil
            if let assistantMessage = streamingAssistantMessage {
                assistantMessage.isStreaming = false
                streamingAssistantMessage = nil
            }
            activeSession?.runtimeState = .idle
            activeSession?.touchUpdatedAt()
            try? sessionStore.save()
            liveThought = ""
            chatViewModel.receiveStreamEvent(event)
            resumeTurnCompletionWaiter()

        case .error(.malformedJSON(line: let line)):
            if debugLogging {
                print("[SessionCoordinator] malformed JSON line: \(line)")
            }
            finishStreamingWithError(message: ChatViewModel.connectionErrorMessage)
            chatViewModel.receiveStreamEvent(event)

        case .error(.connectionFailed(let message)):
            finishStreamingWithError(message: message)
            chatViewModel.showConnectionLost(message: message)

        default:
            chatViewModel.receiveStreamEvent(event)
        }
    }

    private func handleToolCall(_ payload: ToolCallPayload) {
        guard let session = activeSession else { return }

        let event = sessionStore.insertToolCall(
            to: session,
            payload: payload,
            turnIndex: currentTurnIndex
        )
        liveToolEvents.append(event)
        try? sessionStore.save()
        chatViewModel.receiveStreamEvent(.toolCall(payload))
    }

    private func handleToolCallUpdate(_ payload: ToolCallUpdatePayload) {
        guard let session = activeSession else { return }

        guard let event = sessionStore.applyToolCallUpdate(to: session, payload: payload) else {
            return
        }

        if let index = liveToolEvents.firstIndex(where: { $0.id == event.id }) {
            liveToolEvents[index] = event
        } else {
            liveToolEvents.append(event)
        }

        try? sessionStore.save()
        chatViewModel.receiveStreamEvent(.toolCallUpdate(payload))
    }

    private func handlePlan(_ items: [PlanPayload]) {
        guard let session = activeSession else { return }

        let entries = sessionStore.replacePlanEntries(
            for: session,
            turnIndex: currentTurnIndex,
            items: items
        )
        livePlan = entries.sorted { $0.sortOrder < $1.sortOrder }
        try? sessionStore.save()
        chatViewModel.receiveStreamEvent(.plan(items))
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

    private func resetLiveTurnActivity() {
        liveThought = ""
        livePlan = []
    }

    private func reloadLiveActivity(from session: ChatSession) {
        currentTurnIndex = session.sortedMessages.last(where: { $0.role == .user })?.turnIndex ?? 0
        liveToolEvents = session.toolEvents.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt < rhs.startedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let latestPlanTurn = session.planEntries.map(\.turnIndex).max()
        livePlan = session.planEntries
            .filter { $0.turnIndex == latestPlanTurn }
            .sorted { $0.sortOrder < $1.sortOrder }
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

    private func clearActiveSessionState() {
        disconnectTransport()
        activeSession = nil
        cwd = nil
        selectedAgentName = nil
        liveThought = ""
        liveToolEvents = []
        livePlan = []
        streamingAssistantMessage = nil
        chatViewModel.cwd = nil
        chatViewModel.loadMessages(from: [])
        chatViewModel.clearResumeFailure()
    }

    private func disconnectTransport() {
        permissionHandler?.cancelPending()
        transport.disconnect()
    }
}

extension SessionCoordinator {
    /// Prefers ACP stdio when enabled; falls back to headless streaming-json on init failure.
    static func makeTransport(
        grokURL: URL,
        settings: AppSettings,
        permissionHandler: ACPPermissionHandler? = nil
    ) async -> SessionTransport {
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
            debugLogging: settings.debugLogging,
            permissionHandler: permissionHandler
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
import SwiftData
import XCTest
@testable import GrokAgentManager

/// Phase 3 contract: headless-only `SessionCoordinator` owns transport I/O and fans `StreamEvent`s into `ChatViewModel`.
@MainActor
final class SessionCoordinatorTests: XCTestCase {

    private let defaultCWD = URL(fileURLWithPath: "/tmp/grok-ui-project", isDirectory: true)
    private let defaultModel = "grok-build"

    /// Factory avoids evaluating `MockHeadlessTransport()` in a default argument (MainActor isolation).
    private func makeMockTransport() -> MockHeadlessTransport {
        MockHeadlessTransport()
    }

    private func makeSessionStore() -> SessionStore {
        let container = PersistenceController.inMemory
        let context = ModelContext(container)
        return SessionStore(modelContext: context)
    }

    private func makeCoordinator(
        transport: MockHeadlessTransport? = nil,
        grokAvailable: Bool = true,
        sessionStore: SessionStore? = nil,
        permissionHandler: ACPPermissionHandler? = nil
    ) -> (SessionCoordinator, ChatViewModel, MockHeadlessTransport, SessionStore) {
        let transport = transport ?? makeMockTransport()
        let store = sessionStore ?? makeSessionStore()
        let chatViewModel = ChatViewModel(grokAvailable: grokAvailable, cwd: nil, isAuthenticated: true)
        let coordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: store,
            transport: transport,
            permissionHandler: permissionHandler
        )
        return (coordinator, chatViewModel, transport, store)
    }

    private func waitUntil(
        timeout: TimeInterval = 1.0,
        _ predicate: @escaping () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate() { return }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Timed out waiting for condition", file: file, line: line)
    }

    // MARK: - createNewSession

    func testCreateNewSessionSetsCwdOnCoordinatorAndViewModel() async throws {
        let (coordinator, chatViewModel, transport, _) = makeCoordinator()

        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        XCTAssertEqual(coordinator.cwd, defaultCWD)
        XCTAssertEqual(chatViewModel.cwd, defaultCWD)
        XCTAssertEqual(transport.createSessionCalls.count, 1)
        XCTAssertEqual(transport.createSessionCalls[0].cwd, defaultCWD)
        XCTAssertNil(transport.createSessionCalls[0].agentName)
        XCTAssertEqual(transport.createSessionCalls[0].model, defaultModel)
        XCTAssertTrue(transport.connectCalled)
    }

    func testCreateNewSessionPassesAgentNameToTransport() async throws {
        let (coordinator, _, transport, _) = makeCoordinator()

        try await coordinator.createNewSession(cwd: defaultCWD, agent: "my-agent", model: defaultModel)

        XCTAssertEqual(transport.createSessionCalls[0].agentName, "my-agent")
        XCTAssertEqual(coordinator.selectedAgentName, "my-agent")
        XCTAssertTrue(transport.connectCalled)
    }

    // MARK: - sendMessage

    func testSendMessageRoutesPromptThroughTransport() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, chatViewModel, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        chatViewModel.inputText = "Explain SessionCoordinator"

        let sendTask = Task {
            try await coordinator.sendMessage("Explain SessionCoordinator")
        }

        await waitUntil { transport.sendPromptCalls == ["Explain SessionCoordinator"] }

        XCTAssertEqual(chatViewModel.inputText, "")
        XCTAssertEqual(chatViewModel.messages.count, 2)
        XCTAssertEqual(chatViewModel.messages[0].role, .user)
        XCTAssertEqual(chatViewModel.messages[0].content, "Explain SessionCoordinator")
        XCTAssertTrue(chatViewModel.isStreaming)

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
        XCTAssertFalse(chatViewModel.isStreaming)
    }

    func testSendMessageRequiresCwd() async {
        let (coordinator, _, transport, _) = makeCoordinator()

        do {
            try await coordinator.sendMessage("No session yet")
            XCTFail("sendMessage should throw when cwd/session is not configured")
        } catch let error as SessionCoordinatorError {
            XCTAssertEqual(error, .noActiveSession)
        } catch {
            XCTFail("Expected SessionCoordinatorError.noActiveSession, got \(error)")
        }

        XCTAssertTrue(transport.sendPromptCalls.isEmpty)
    }

    // MARK: - event routing

    func testMessageChunkFromTransportUpdatesChatViewModel() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, chatViewModel, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Hi") }
        await waitUntil { transport.sendPromptCalls == ["Hi"] }

        transport.emit(.messageChunk("Hello"))
        transport.emit(.messageChunk(" Grok"))

        await waitUntil {
            chatViewModel.messages.last?.content == "Hello Grok"
        }

        XCTAssertEqual(chatViewModel.messages.last?.role, .assistant)
        XCTAssertTrue(chatViewModel.isStreaming)

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
    }

    func testThoughtChunkFromTransportUpdatesLiveThought() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, _, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Think about this") }
        await waitUntil { transport.sendPromptCalls == ["Think about this"] }

        transport.emit(.thoughtChunk("Considering options"))
        transport.emit(.thoughtChunk("…"))

        await waitUntil {
            coordinator.liveThought == "Considering options…"
        }

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
    }

    func testTurnCompleteFromTransportClearsStreamingState() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, chatViewModel, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Done?") }
        await waitUntil { transport.sendPromptCalls == ["Done?"] }

        transport.emit(.messageChunk("Yes"))
        transport.emit(.turnComplete(stopReason: "end_turn"))

        try await sendTask.value

        XCTAssertFalse(chatViewModel.isStreaming)
        XCTAssertTrue(coordinator.liveThought.isEmpty)
        XCTAssertEqual(chatViewModel.messages.last?.content, "Yes")
        XCTAssertFalse(chatViewModel.messages.last?.isStreaming ?? true)
    }

    func testDisconnectTransportCancelsPendingPermissionPrompt() async throws {
        let handler = ACPPermissionHandler(autoApprove: false)
        let store = makeSessionStore()
        let (coordinator, _, _, _) = makeCoordinator(sessionStore: store, permissionHandler: handler)

        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let params = RequestPermissionParams(
            sessionId: "sess-1",
            toolCall: RequestPermissionToolCall(toolCallId: "tc-1", tool: "Bash", title: "Run ls"),
            options: [
                PermissionOption(optionId: "allow-once", name: "Allow once", kind: "allow_once"),
                PermissionOption(optionId: "reject-once", name: "Reject", kind: "reject_once"),
            ]
        )

        let permissionTask = Task {
            await handler.handleACPRequest(id: .int(42), params: params)
        }

        await waitUntil { handler.pendingPrompt != nil }

        let secondSession = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel,
            agentName: nil
        )
        try store.save()
        try await coordinator.selectSession(secondSession)

        let result = await permissionTask.value

        XCTAssertEqual(result, RequestPermissionResult(outcome: .cancelled))
        XCTAssertNil(handler.pendingPrompt)
    }

    func testTransportErrorSurfacesInChatViewModelBanner() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, chatViewModel, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Trigger error") }
        await waitUntil { transport.sendPromptCalls == ["Trigger error"] }

        transport.emit(.error(.connectionFailed("process exited")))
        transport.emit(.turnComplete(stopReason: nil as String?))
        try await sendTask.value

        await waitUntil {
            chatViewModel.banner == .connectionLost("process exited")
        }

        XCTAssertFalse(chatViewModel.isStreaming)
    }

    func testTransportMalformedJSONErrorSurfacesInChatViewModelBanner() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, chatViewModel, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Trigger malformed JSON") }
        await waitUntil { transport.sendPromptCalls == ["Trigger malformed JSON"] }

        transport.emit(.error(.malformedJSON(line: "bad")))
        transport.emit(.turnComplete(stopReason: nil as String?))
        try await sendTask.value

        await waitUntil {
            chatViewModel.banner == .error(ChatViewModel.connectionErrorMessage)
        }

        XCTAssertFalse(chatViewModel.isStreaming)
    }

    func testEnsureSessionLoadedReloadsPersistedMessagesForActiveSession() async throws {
        let (coordinator, chatViewModel, _, store) = makeCoordinator()
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)
        let session = try XCTUnwrap(coordinator.activeSession)
        _ = try store.appendMessage(to: session, role: .user, content: "Stored", isStreaming: false)
        try store.save()

        chatViewModel.messages = []

        try await coordinator.ensureSessionLoaded(sessionID: session.id)

        XCTAssertEqual(chatViewModel.messages.count, 1)
        XCTAssertEqual(chatViewModel.messages[0].content, "Stored")
    }

    func testSendMessagePromptFailureKeepsPersistedMessagesInViewModel() async throws {
        let transport = makeMockTransport()
        transport.sendPromptError = ACPClientError.processTerminated

        let (coordinator, chatViewModel, _, store) = makeCoordinator(transport: transport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)
        try await coordinator.sendMessage("Hello")

        XCTAssertEqual(chatViewModel.messages.count, 2)
        XCTAssertEqual(chatViewModel.messages[0].role, .user)
        XCTAssertEqual(chatViewModel.messages[0].content, "Hello")
        XCTAssertFalse(chatViewModel.isStreaming)
        XCTAssertNotNil(chatViewModel.toastBanner)

        let persisted = try XCTUnwrap(coordinator.activeSession)
        XCTAssertEqual(persisted.sortedMessages.count, 2)
        XCTAssertEqual(persisted.sortedMessages[0].content, "Hello")
        try store.save()
    }

    func testSendMessagePreservesStreamedAssistantTextAfterPromptReturns() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.sendPromptHandler = { _, emit in
            emit(.messageChunk("Hello"))
            emit(.messageChunk(" Grok"))
            emit(.turnComplete(stopReason: "end_turn"))
        }

        let (coordinator, chatViewModel, _, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        try await coordinator.sendMessage("Hi")

        XCTAssertEqual(chatViewModel.messages.last?.content, "Hello Grok")
        XCTAssertFalse(chatViewModel.isStreaming)
    }

    func testSendMessageChunkPersistsToSwiftDataDuringStream() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.sendPromptHandler = { _, emit in
            emit(.messageChunk("Persisted"))
            emit(.turnComplete(stopReason: "end_turn"))
        }

        let (coordinator, _, _, store) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        try await coordinator.sendMessage("Hi")

        let session = try XCTUnwrap(coordinator.activeSession)
        let assistant = try XCTUnwrap(session.sortedMessages.last { $0.role == .assistant })
        XCTAssertEqual(assistant.content, "Persisted")
        try store.save()
    }

    func testEnsureSessionLoadedSkipsSyncWhileStreaming() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.autoEmitTurnComplete = false

        let (coordinator, chatViewModel, transport, store) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)
        let session = try XCTUnwrap(coordinator.activeSession)

        let sendTask = Task { try await coordinator.sendMessage("Streaming") }
        await waitUntil { transport.sendPromptCalls == ["Streaming"] }

        transport.emit(.messageChunk("Partial"))
        await waitUntil { chatViewModel.messages.last?.content == "Partial" }

        let messageCountBeforeEnsure = chatViewModel.messages.count
        try await coordinator.ensureSessionLoaded(sessionID: session.id)

        XCTAssertEqual(chatViewModel.messages.count, messageCountBeforeEnsure)
        XCTAssertEqual(chatViewModel.messages.last?.content, "Partial")

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
        XCTAssertEqual(chatViewModel.messages.last?.content, "Partial")
        try store.save()
    }

    func testSendMessageReattachesTransportWhenGrokSessionIdMissing() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.sendPromptHandler = { _, emit in
            emit(.messageChunk("Hello again"))
            emit(.turnComplete(stopReason: "end_turn"))
        }

        let (coordinator, chatViewModel, transport, _) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        XCTAssertTrue(coordinator.isTransportAttached)
        transport.grokSessionId = nil

        try await coordinator.sendMessage("Retry")

        XCTAssertTrue(coordinator.isTransportAttached)
        XCTAssertEqual(chatViewModel.messages.last?.content, "Hello again")
    }

    func testSendMessageRollsBackEmptyTurnWhenPromptFails() async throws {
        let transport = makeMockTransport()
        transport.sendPromptError = SessionCoordinatorError.grokSessionNotAttached

        let (coordinator, chatViewModel, _, store) = makeCoordinator(transport: transport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let messageCountBefore = chatViewModel.messages.count
        try await coordinator.sendMessage("Retry")

        XCTAssertEqual(chatViewModel.messages.count, messageCountBefore)
        XCTAssertFalse(chatViewModel.isStreaming)
        XCTAssertNotNil(chatViewModel.toastBanner)

        let session = try XCTUnwrap(coordinator.activeSession)
        XCTAssertEqual(session.sortedMessages.count, messageCountBefore)
        try store.save()
    }

    func testEnsureSessionLoadedDoesNotWipeViewModelWhenPersistedAssistantIsStale() async throws {
        let mockTransport = makeMockTransport()
        mockTransport.sendPromptHandler = { _, emit in
            emit(.messageChunk("Streamed reply"))
            emit(.turnComplete(stopReason: "end_turn"))
        }

        let (coordinator, chatViewModel, _, store) = makeCoordinator(transport: mockTransport)
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)
        let session = try XCTUnwrap(coordinator.activeSession)

        try await coordinator.sendMessage("Hi")

        XCTAssertEqual(chatViewModel.messages.last?.content, "Streamed reply")

        let assistant = try XCTUnwrap(session.sortedMessages.last { $0.role == .assistant })
        assistant.content = ""
        try store.save()

        try await coordinator.ensureSessionLoaded(sessionID: session.id)

        XCTAssertEqual(chatViewModel.messages.last?.content, "Streamed reply")
    }
}

// MARK: - Test doubles (test file only)

@MainActor
private final class MockHeadlessTransport: SessionTransport {
    var grokSessionId: String?

    private(set) var connectCalled = false
    private(set) var disconnectCalled = false
    private(set) var createSessionCalls: [(cwd: URL, agentName: String?, model: String)] = []
    private(set) var loadSessionCalls: [(grokSessionId: String, cwd: URL)] = []
    private(set) var sendPromptCalls: [String] = []
    var sendPromptError: Error?
    var autoEmitTurnComplete = true
    var sendPromptHandler: ((String, (StreamEvent) -> Void) async throws -> Void)?

    private var continuation: AsyncStream<StreamEvent>.Continuation?
    private let stream: AsyncStream<StreamEvent>

    init() {
        var capturedContinuation: AsyncStream<StreamEvent>.Continuation?
        stream = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        continuation = capturedContinuation
    }

    var events: AsyncStream<StreamEvent> {
        stream
    }

    func connect() async throws {
        connectCalled = true
    }

    func createSession(cwd: URL, agentName: String?, model: String) async throws -> String {
        createSessionCalls.append((cwd, agentName, model))
        let sessionID = "mock-session-\(createSessionCalls.count)"
        grokSessionId = sessionID
        return sessionID
    }

    func loadSession(grokSessionId: String, cwd: URL) async throws {
        loadSessionCalls.append((grokSessionId, cwd))
        self.grokSessionId = grokSessionId
    }

    func sendPrompt(_ text: String) async throws {
        sendPromptCalls.append(text)
        if let sendPromptError {
            throw sendPromptError
        }
        if let sendPromptHandler {
            try await sendPromptHandler(text) { self.emit($0) }
            return
        }
        if autoEmitTurnComplete {
            emit(.turnComplete(stopReason: "end_turn"))
        }
    }

    func disconnect() {
        disconnectCalled = true
        grokSessionId = nil
    }

    func shutdown() {
        disconnectCalled = true
        continuation?.finish()
    }

    func emit(_ event: StreamEvent) {
        continuation?.yield(event)
    }
}
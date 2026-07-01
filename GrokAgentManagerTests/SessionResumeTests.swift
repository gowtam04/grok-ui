import SwiftData
import XCTest
@testable import GrokAgentManager

/// Phase 9 contract: resume via `session/load`, historical message hydration, load-failure recovery, and sidebar CRUD.
@MainActor
final class SessionResumeTests: XCTestCase {

    private let defaultCWD = URL(fileURLWithPath: "/tmp/grok-ui-resume", isDirectory: true)
    private let defaultModel = "grok-build"

    private func makeSessionStore() -> SessionStore {
        let container = PersistenceController.inMemory
        let context = ModelContext(container)
        return SessionStore(modelContext: context)
    }

    private func makeCoordinator(
        transport: MockResumeTransport,
        sessionStore: SessionStore? = nil
    ) -> (SessionCoordinator, ChatViewModel, SessionStore) {
        let store = sessionStore ?? makeSessionStore()
        let chatViewModel = ChatViewModel(grokAvailable: true, cwd: nil, isAuthenticated: true)
        let coordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: store,
            transport: transport
        )
        return (coordinator, chatViewModel, store)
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

    // MARK: - Resume vs create

    func testSelectSessionWithGrokSessionIdUsesLoadSession() async throws {
        let transport = MockResumeTransport()
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel,
            agentName: "resume-agent"
        )
        session.grokSessionId = "grok-session-42"
        session.isAgentLocked = true
        _ = try store.appendMessage(to: session, role: .user, content: "Hello")
        try store.save()

        let (coordinator, _, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(session)

        XCTAssertEqual(transport.loadSessionCalls.count, 1)
        XCTAssertEqual(transport.loadSessionCalls[0].grokSessionId, "grok-session-42")
        XCTAssertEqual(transport.loadSessionCalls[0].cwd, defaultCWD)
        XCTAssertTrue(transport.createSessionCalls.isEmpty)
        XCTAssertEqual(coordinator.activeSession?.grokSessionId, "grok-session-42")
    }

    func testSelectSessionWithoutGrokSessionIdCreatesNewSession() async throws {
        let transport = MockResumeTransport()
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel
        )
        try store.save()

        let (coordinator, _, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(session)

        XCTAssertEqual(transport.createSessionCalls.count, 1)
        XCTAssertEqual(transport.createSessionCalls[0].cwd, defaultCWD)
        XCTAssertEqual(transport.createSessionCalls[0].model, defaultModel)
        XCTAssertTrue(transport.loadSessionCalls.isEmpty)
        XCTAssertEqual(coordinator.activeSession?.grokSessionId, "mock-session-1")
    }

    // MARK: - Historical messages

    func testSelectSessionLoadsHistoricalMessagesIntoChatViewModel() async throws {
        let transport = MockResumeTransport()
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel
        )
        _ = try store.appendMessage(to: session, role: .user, content: "First question")
        _ = try store.appendMessage(to: session, role: .assistant, content: "First answer")
        try store.save()

        let (coordinator, chatViewModel, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(session)

        XCTAssertEqual(chatViewModel.messages.count, 2)
        XCTAssertEqual(chatViewModel.messages[0].role, .user)
        XCTAssertEqual(chatViewModel.messages[0].content, "First question")
        XCTAssertEqual(chatViewModel.messages[1].role, .assistant)
        XCTAssertEqual(chatViewModel.messages[1].content, "First answer")
    }

    // MARK: - Resume failure + Start Fresh

    func testSelectSessionResumeFailureShowsBannerAndKeepsMessages() async throws {
        let transport = MockResumeTransport()
        transport.loadSessionError = ResumeTestError.sessionMissing
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel
        )
        session.grokSessionId = "missing-grok-session"
        _ = try store.appendMessage(to: session, role: .user, content: "Persisted prompt")
        try store.save()

        let (coordinator, chatViewModel, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(session)

        XCTAssertEqual(chatViewModel.messages.count, 1)
        XCTAssertEqual(chatViewModel.messages[0].content, "Persisted prompt")
        XCTAssertEqual(chatViewModel.banner, .resumeFailed("Grok session files are missing."))
        XCTAssertFalse(chatViewModel.canSend)
        XCTAssertEqual(coordinator.activeSession?.runtimeState, .error)
        XCTAssertEqual(coordinator.activeSession?.lastError, "Grok session files are missing.")
    }

    func testStartFreshClearsGrokSessionIdAndCreatesNewSession() async throws {
        let transport = MockResumeTransport()
        transport.loadSessionError = ResumeTestError.sessionMissing
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel,
            agentName: "my-agent"
        )
        session.grokSessionId = "stale-grok-session"
        try store.save()

        let (coordinator, chatViewModel, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(session)

        XCTAssertEqual(chatViewModel.banner, .resumeFailed("Grok session files are missing."))

        try await coordinator.startFreshSession()

        XCTAssertNil(chatViewModel.banner)
        XCTAssertEqual(transport.createSessionCalls.count, 1)
        XCTAssertEqual(transport.createSessionCalls[0].agentName, "my-agent")
        XCTAssertEqual(coordinator.activeSession?.grokSessionId, "mock-session-1")
        XCTAssertNil(coordinator.activeSession?.lastError)
        XCTAssertNotEqual(coordinator.activeSession?.runtimeState, .error)
    }

    // MARK: - Sidebar CRUD

    func testRenameSessionUpdatesTitle() throws {
        let transport = MockResumeTransport()
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel
        )
        try store.save()

        let (coordinator, _, _) = makeCoordinator(transport: transport, sessionStore: store)
        try coordinator.renameSession(session, title: "  Refactor auth flow  ")

        XCTAssertEqual(session.title, "Refactor auth flow")
    }

    func testDeleteSessionRemovesFromStoreAndClearsActiveState() async throws {
        let transport = MockResumeTransport()
        let store = makeSessionStore()
        let session = try store.createSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel
        )
        _ = try store.appendMessage(to: session, role: .user, content: "To delete")
        try store.save()

        let (coordinator, chatViewModel, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(session)
        XCTAssertEqual(coordinator.activeSession?.id, session.id)

        try coordinator.deleteSession(session)

        XCTAssertNil(coordinator.activeSession)
        XCTAssertNil(chatViewModel.cwd)
        XCTAssertTrue(chatViewModel.messages.isEmpty)
        XCTAssertTrue(try store.fetchAll().isEmpty)
        XCTAssertTrue(transport.disconnectCalled)
    }

    func testDeleteProjectClearsActiveState() async throws {
        let transport = MockResumeTransport()
        let store = makeSessionStore()
        let deletePath = defaultCWD.path
        let keepPath = "/tmp/other-project"

        let activeSession = try store.createSession(cwdPath: deletePath, modelId: defaultModel)
        _ = try store.createSession(cwdPath: deletePath, modelId: defaultModel)
        _ = try store.createSession(cwdPath: keepPath, modelId: defaultModel)
        _ = try store.appendMessage(to: activeSession, role: .user, content: "Active")
        try store.save()

        let (coordinator, chatViewModel, _) = makeCoordinator(transport: transport, sessionStore: store)
        try await coordinator.selectSession(activeSession)
        XCTAssertEqual(coordinator.activeSession?.id, activeSession.id)

        try coordinator.deleteProject(cwdPath: deletePath)

        XCTAssertNil(coordinator.activeSession)
        XCTAssertNil(chatViewModel.cwd)
        XCTAssertTrue(chatViewModel.messages.isEmpty)
        XCTAssertEqual(try store.fetchAll().count, 1)
        XCTAssertEqual(try store.fetchAll().first?.cwdPath, keepPath)
        XCTAssertTrue(transport.disconnectCalled)
    }

    // MARK: - SessionRuntime unit tests

    func testAttachmentStrategyResumeWhenGrokSessionIdPresent() {
        let session = ChatSession(
            cwdPath: defaultCWD.path,
            modelId: defaultModel,
            grokSessionId: "abc-123"
        )

        XCTAssertEqual(
            SessionRuntime.attachmentStrategy(for: session),
            .resume(grokSessionId: "abc-123")
        )
    }

    func testAttachmentStrategyCreateNewWhenGrokSessionIdMissing() {
        let session = ChatSession(cwdPath: defaultCWD.path, modelId: defaultModel)

        XCTAssertEqual(SessionRuntime.attachmentStrategy(for: session), .createNew)
    }
}

// MARK: - Test doubles

private enum ResumeTestError: LocalizedError, Equatable {
    case sessionMissing

    var errorDescription: String? {
        switch self {
        case .sessionMissing:
            return "Grok session files are missing."
        }
    }
}

@MainActor
private final class MockResumeTransport: SessionTransport {
    var grokSessionId: String?

    var loadSessionError: Error?
    private(set) var connectCalled = false
    private(set) var disconnectCalled = false
    private(set) var createSessionCalls: [(cwd: URL, agentName: String?, model: String)] = []
    private(set) var loadSessionCalls: [(grokSessionId: String, cwd: URL)] = []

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
        if let loadSessionError {
            throw loadSessionError
        }
        self.grokSessionId = grokSessionId
    }

    func sendPrompt(_ text: String) async throws {}

    func disconnect() {
        disconnectCalled = true
        grokSessionId = nil
    }
}
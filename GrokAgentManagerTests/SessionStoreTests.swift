import SwiftData
import XCTest
@testable import GrokAgentManager

/// Phase 4 contract: `SessionStore` performs SwiftData CRUD for `ChatSession` and `ChatMessage`.
///
/// **Phase 4 message model:** Uses SwiftData `@Model` entities (`ChatSession`, `ChatMessage`), not the
/// Phase 3 in-memory `ChatMessage` struct in `Features/Chat`.
@MainActor
final class SessionStoreTests: XCTestCase {

    private var container: ModelContainer!
    private var modelContext: ModelContext!
    private var store: SessionStore!

    override func setUp() async throws {
        try await super.setUp()
        container = PersistenceController.inMemory
        modelContext = ModelContext(container)
        store = SessionStore(modelContext: modelContext)
    }

    override func tearDown() async throws {
        store = nil
        modelContext = nil
        container = nil
        try await super.tearDown()
    }

    // MARK: - createSession

    func testCreateSessionPersistsCwdModelAndOptionalAgent() throws {
        let session = try store.createSession(
            cwdPath: "/Users/test/Projects/demo",
            modelId: "grok-build",
            agentName: "code-reviewer"
        )
        try store.save()

        XCTAssertEqual(session.cwdPath, "/Users/test/Projects/demo")
        XCTAssertEqual(session.modelId, "grok-build")
        XCTAssertEqual(session.agentName, "code-reviewer")
        XCTAssertEqual(session.title, "New Session")
        XCTAssertEqual(session.runtimeState, .draft)

        let fetched = try store.fetchAll()
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched[0].id, session.id)
    }

    func testCreateSessionWithoutAgentLeavesAgentNameNil() throws {
        let session = try store.createSession(
            cwdPath: "/Users/test/Projects/demo",
            modelId: "grok-build",
            agentName: nil
        )
        try store.save()

        XCTAssertNil(session.agentName)
    }

    // MARK: - appendMessage

    func testAppendMessageAddsUserAndAssistantMessagesToSession() throws {
        let session = try store.createSession(
            cwdPath: "/Users/test/Projects/demo",
            modelId: "grok-build"
        )

        let userMessage = try store.appendMessage(to: session, role: .user, content: "Hello")
        let assistantMessage = try store.appendMessage(
            to: session,
            role: .assistant,
            content: "Hi there"
        )
        try store.save()

        XCTAssertEqual(userMessage.role, .user)
        XCTAssertEqual(userMessage.content, "Hello")
        XCTAssertFalse(userMessage.isStreaming)

        XCTAssertEqual(assistantMessage.role, .assistant)
        XCTAssertEqual(assistantMessage.content, "Hi there")
        XCTAssertFalse(assistantMessage.isStreaming)

        XCTAssertEqual(session.messages.count, 2)

        let sorted = session.sortedMessages
        XCTAssertEqual(sorted.count, 2)
        XCTAssertEqual(sorted[0].id, userMessage.id)
        XCTAssertEqual(sorted[1].id, assistantMessage.id)
    }

    // MARK: - fetchAll

    func testFetchAllReturnsSessionsSortedByUpdatedAtDescending() throws {
        let older = try store.createSession(cwdPath: "/tmp/older", modelId: "grok-build")
        older.updatedAt = Date(timeIntervalSince1970: 1_000)
        try store.save()

        let newer = try store.createSession(cwdPath: "/tmp/newer", modelId: "grok-build")
        newer.updatedAt = Date(timeIntervalSince1970: 2_000)
        try store.save()

        let sessions = try store.fetchAll()

        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions[0].id, newer.id)
        XCTAssertEqual(sessions[1].id, older.id)
    }

    // MARK: - delete

    func testDeleteSessionCascadesMessages() throws {
        let session = try store.createSession(cwdPath: "/tmp/delete-me", modelId: "grok-build")
        _ = try store.appendMessage(to: session, role: .user, content: "First")
        _ = try store.appendMessage(to: session, role: .assistant, content: "Second")
        try store.save()

        try store.delete(session)
        try store.save()

        XCTAssertTrue(try store.fetchAll().isEmpty)

        let remainingMessages = try modelContext.fetch(FetchDescriptor<ChatMessage>())
        XCTAssertTrue(remainingMessages.isEmpty, "Deleting a session should cascade-delete its messages")
    }

    func testDeleteSessionsByCwdPathRemovesAllMatching() throws {
        let keepPath = "/tmp/keep-project"
        let deletePath = "/tmp/delete-project"

        _ = try store.createSession(cwdPath: deletePath, modelId: "grok-build")
        _ = try store.createSession(cwdPath: deletePath, modelId: "grok-build")
        _ = try store.createSession(cwdPath: keepPath, modelId: "grok-build")
        try store.save()

        let deleted = try store.deleteSessions(cwdPath: deletePath)
        try store.save()

        XCTAssertEqual(deleted.count, 2)
        XCTAssertEqual(try store.fetchAll().count, 1)
        XCTAssertEqual(try store.fetchAll().first?.cwdPath, keepPath)
    }

    // MARK: - update title

    func testUpdateSessionTitlePersistsAfterSave() throws {
        let session = try store.createSession(cwdPath: "/tmp/title", modelId: "grok-build")
        session.title = "Refactored persistence layer"
        try store.save()

        let reloaded = try store.fetchAll().first { $0.id == session.id }

        XCTAssertEqual(reloaded?.title, "Refactored persistence layer")
    }

    // MARK: - save / reload

    func testSavePersistsAcrossNewSessionStoreInstanceWithSameContainer() throws {
        let sessionID: UUID

        let session = try store.createSession(cwdPath: "/tmp/persist", modelId: "grok-build")
        _ = try store.appendMessage(to: session, role: .user, content: "persist me")
        try store.save()
        sessionID = session.id

        let freshContext = ModelContext(container)
        let reloadedStore = SessionStore(modelContext: freshContext)
        let sessions = try reloadedStore.fetchAll()

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].id, sessionID)
        XCTAssertEqual(sessions[0].cwdPath, "/tmp/persist")
        XCTAssertEqual(sessions[0].messages.count, 1)
        XCTAssertEqual(sessions[0].messages[0].role, .user)
        XCTAssertEqual(sessions[0].messages[0].content, "persist me")
    }
}
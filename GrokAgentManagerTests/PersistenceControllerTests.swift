import SwiftData
import XCTest
@testable import GrokAgentManager

/// Phase 4 contract: `PersistenceController` owns the SwiftData `ModelContainer` for app and test use.
final class PersistenceControllerTests: XCTestCase {

    // MARK: - Container creation

    func testSharedContainerCreationSucceeds() {
        XCTAssertNotNil(PersistenceController.shared)
    }

    func testInMemoryContainerCreationSucceeds() {
        XCTAssertNotNil(PersistenceController.inMemory)
    }

    // MARK: - Schema

    func testSchemaIncludesChatSessionChatMessageToolCallEventAndPlanEntry() throws {
        let container = PersistenceController.inMemory
        let context = ModelContext(container)

        let session = ChatSession(
            cwdPath: "/tmp/schema-test",
            modelId: "grok-build"
        )
        context.insert(session)

        let message = ChatMessage(
            role: .user,
            content: "schema probe",
            session: session
        )
        context.insert(message)

        let toolEvent = ToolCallEvent(
            session: session,
            toolName: "Read",
            status: .pending,
            turnIndex: 0
        )
        context.insert(toolEvent)

        let planEntry = PlanEntry(
            session: session,
            content: "Verify SwiftData schema",
            status: .pending,
            sortOrder: 0,
            turnIndex: 0
        )
        context.insert(planEntry)

        try context.save()

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChatSession>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChatMessage>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ToolCallEvent>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PlanEntry>()), 1)
    }
}
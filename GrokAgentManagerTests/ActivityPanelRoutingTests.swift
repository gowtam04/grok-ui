import SwiftData
import XCTest
@testable import GrokAgentManager

/// Phase 6 contract: `SessionCoordinator` routes tool/plan `StreamEvent`s into SwiftData and live activity state.
@MainActor
final class ActivityPanelRoutingTests: XCTestCase {

    private let defaultCWD = URL(fileURLWithPath: "/tmp/grok-ui-activity", isDirectory: true)
    private let defaultModel = "grok-build"

    private func makeCoordinator() -> (SessionCoordinator, MockActivityTransport, SessionStore) {
        let container = PersistenceController.inMemory
        let store = SessionStore(modelContext: ModelContext(container))
        let transport = MockActivityTransport()
        let chatViewModel = ChatViewModel(grokAvailable: true, cwd: nil)
        let coordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: store,
            transport: transport
        )
        return (coordinator, transport, store)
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

    func testToolCallSequencePersistsStatusTransitions() async throws {
        let (coordinator, transport, store) = makeCoordinator()
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Inspect repository") }
        await waitUntil { transport.sendPromptCalls == ["Inspect repository"] }

        transport.emit(
            .toolCall(
                ToolCallPayload(
                    grokToolCallId: "tc-1",
                    toolName: "Read",
                    title: "Reading README",
                    status: .pending,
                    inputSummary: "path: README.md",
                    isSubagent: false
                )
            )
        )

        await waitUntil {
            coordinator.liveToolEvents.count == 1
                && coordinator.liveToolEvents[0].status == .pending
        }

        transport.emit(
            .toolCallUpdate(
                ToolCallUpdatePayload(
                    grokToolCallId: "tc-1",
                    status: .running,
                    outputSummary: nil,
                    title: nil
                )
            )
        )

        await waitUntil {
            coordinator.liveToolEvents.first?.status == .running
        }

        transport.emit(
            .toolCallUpdate(
                ToolCallUpdatePayload(
                    grokToolCallId: "tc-1",
                    status: .completed,
                    outputSummary: "Read 42 lines from README.md",
                    title: nil
                )
            )
        )

        await waitUntil {
            coordinator.liveToolEvents.first?.status == .completed
                && coordinator.liveToolEvents.first?.outputSummary == "Read 42 lines from README.md"
        }

        guard let session = coordinator.activeSession else {
            return XCTFail("Expected active session")
        }

        let persisted = try store.fetch(id: session.id)
        XCTAssertEqual(persisted?.toolEvents.count, 1)
        XCTAssertEqual(persisted?.toolEvents.first?.grokToolCallId, "tc-1")
        XCTAssertEqual(persisted?.toolEvents.first?.status, .completed)
        XCTAssertEqual(persisted?.toolEvents.first?.outputSummary, "Read 42 lines from README.md")
        XCTAssertNotNil(persisted?.toolEvents.first?.completedAt)

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
    }

    func testPlanEventReplacesEntriesForTurnAndUpdatesLivePlan() async throws {
        let (coordinator, transport, store) = makeCoordinator()
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Plan this feature") }
        await waitUntil { transport.sendPromptCalls == ["Plan this feature"] }

        transport.emit(
            .plan([
                PlanPayload(content: "Read architecture docs", status: .pending),
                PlanPayload(content: "Implement activity panel", status: .in_progress),
            ])
        )

        await waitUntil {
            coordinator.livePlan.count == 2
        }

        transport.emit(
            .plan([
                PlanPayload(content: "Read architecture docs", status: .completed),
                PlanPayload(content: "Implement activity panel", status: .completed),
            ])
        )

        await waitUntil {
            coordinator.livePlan.count == 2
                && coordinator.livePlan.allSatisfy { $0.status == .completed }
        }

        guard let session = coordinator.activeSession else {
            return XCTFail("Expected active session")
        }

        let persisted = try store.fetch(id: session.id)
        XCTAssertEqual(persisted?.planEntries.count, 2)
        XCTAssertTrue(persisted?.planEntries.allSatisfy { $0.status == .completed } ?? false)

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
    }

    func testSendMessageClearsLiveThoughtAndPlanForNewTurn() async throws {
        let (coordinator, transport, _) = makeCoordinator()
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let firstSendTask = Task { try await coordinator.sendMessage("First turn") }
        await waitUntil { transport.sendPromptCalls == ["First turn"] }

        transport.emit(
            .plan([
                PlanPayload(content: "Step one", status: .in_progress),
            ])
        )
        transport.emit(.thoughtChunk("Still thinking"))

        await waitUntil {
            coordinator.livePlan.count == 1 && coordinator.liveThought == "Still thinking"
        }

        transport.emit(.turnComplete(stopReason: "end_turn"))

        await waitUntil {
            coordinator.liveThought.isEmpty && coordinator.livePlan.count == 1
        }
        try await firstSendTask.value

        let secondSendTask = Task { try await coordinator.sendMessage("Second turn") }
        await waitUntil { transport.sendPromptCalls.count == 2 }
        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await secondSendTask.value

        XCTAssertTrue(coordinator.livePlan.isEmpty)
        XCTAssertTrue(coordinator.liveThought.isEmpty)
    }

    func testThoughtChunkUpdatesLiveThoughtForActivityPanel() async throws {
        let (coordinator, transport, _) = makeCoordinator()
        try await coordinator.createNewSession(cwd: defaultCWD, agent: nil, model: defaultModel)

        let sendTask = Task { try await coordinator.sendMessage("Think") }
        await waitUntil { transport.sendPromptCalls == ["Think"] }

        transport.emit(.thoughtChunk("Considering "))
        transport.emit(.thoughtChunk("options"))

        await waitUntil {
            coordinator.liveThought == "Considering options"
        }

        transport.emit(.turnComplete(stopReason: "end_turn"))
        try await sendTask.value
    }
}

// MARK: - Test doubles

@MainActor
private final class MockActivityTransport: SessionTransport {
    var grokSessionId: String?
    private(set) var sendPromptCalls: [String] = []

    private var continuation: AsyncStream<StreamEvent>.Continuation?
    private let stream: AsyncStream<StreamEvent>

    init() {
        var capturedContinuation: AsyncStream<StreamEvent>.Continuation?
        stream = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        continuation = capturedContinuation
    }

    var events: AsyncStream<StreamEvent> { stream }

    func connect() async throws {}

    func createSession(cwd: URL, agentName: String?, model: String) async throws -> String {
        let sessionID = "mock-activity-session"
        grokSessionId = sessionID
        return sessionID
    }

    func loadSession(grokSessionId: String, cwd: URL) async throws {
        self.grokSessionId = grokSessionId
    }

    func sendPrompt(_ text: String) async throws {
        sendPromptCalls.append(text)
    }

    func disconnect() {}

    func shutdown() {
        continuation?.finish()
    }

    func emit(_ event: StreamEvent) {
        continuation?.yield(event)
    }
}
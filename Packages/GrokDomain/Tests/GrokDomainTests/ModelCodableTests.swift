import XCTest
import GrokDomain

/// Lightweight construct + Codable-readiness tests for Phase 1 domain models.
/// Field sets follow `docs/architecture/data-model.md`. Key names are not over-specified.
final class ModelCodableTests: XCTestCase {

    // MARK: - Enums

    func testSessionStatusCasesExist() {
        let all: [SessionStatus] = [
            .draft, .active, .streaming, .idle, .error, .archived,
        ]
        XCTAssertEqual(all.count, 6)
        XCTAssertEqual(SessionStatus.draft, SessionStatus.draft)
        XCTAssertNotEqual(SessionStatus.draft, SessionStatus.archived)
    }

    func testMessageRoleCasesExist() {
        let all: [MessageRole] = [.user, .assistant, .system]
        XCTAssertEqual(all.count, 3)
    }

    func testToolCallStatusCasesExist() {
        let all: [ToolCallStatus] = [.pending, .running, .complete, .error]
        XCTAssertEqual(all.count, 4)
    }

    func testPlanItemStatusCasesExist() {
        let all: [PlanItemStatus] = [.pending, .inProgress, .completed, .cancelled]
        XCTAssertEqual(all.count, 4)
    }

    func testAgentSourceCasesExist() {
        let all: [AgentSource] = [.user, .project, .builtIn]
        XCTAssertEqual(all.count, 3)
    }

    func testAuthStatusCasesExist() {
        let all: [AuthStatus] = [
            .checking, .authenticated, .notAuthenticated, .error,
        ]
        XCTAssertEqual(all.count, 4)
    }

    func testTransportKindCasesExist() {
        let all: [TransportKind] = [.acp, .streamingJson]
        XCTAssertEqual(all.count, 2)
    }

    // MARK: - Core model construction

    func testMessageConstruction() {
        let id = UUID()
        let created = Date(timeIntervalSince1970: 1_720_000_000)
        let message = Message(
            id: id,
            role: .user,
            content: "Hello",
            createdAt: created,
            isStreaming: false
        )
        XCTAssertEqual(message.id, id)
        XCTAssertEqual(message.role, .user)
        XCTAssertEqual(message.content, "Hello")
        XCTAssertEqual(message.createdAt, created)
        XCTAssertFalse(message.isStreaming)
    }

    func testSessionConstructionWithRequiredFields() {
        let id = UUID()
        let created = Date(timeIntervalSince1970: 1_720_000_000)
        let updated = Date(timeIntervalSince1970: 1_720_000_100)
        let session = Session(
            id: id,
            grokSessionId: nil,
            title: "New Session",
            cwd: "/Users/me/Projects/app",
            agentName: "code-review",
            model: "grok-build",
            transport: .acp,
            status: .draft,
            messages: [],
            toolCalls: [],
            thoughtText: "",
            plan: nil,
            createdAt: created,
            updatedAt: updated,
            hasSentFirstPrompt: false
        )
        XCTAssertEqual(session.id, id)
        XCTAssertNil(session.grokSessionId)
        XCTAssertEqual(session.title, "New Session")
        XCTAssertEqual(session.cwd, "/Users/me/Projects/app")
        XCTAssertEqual(session.agentName, "code-review")
        XCTAssertEqual(session.model, "grok-build")
        XCTAssertEqual(session.transport, .acp)
        XCTAssertEqual(session.status, .draft)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(session.toolCalls.isEmpty)
        XCTAssertEqual(session.thoughtText, "")
        XCTAssertNil(session.plan)
        XCTAssertFalse(session.hasSentFirstPrompt)
    }

    func testToolCallRecordConstruction() {
        let record = ToolCallRecord(
            id: "call-1",
            name: "read_file",
            status: .running,
            argumentsSummary: #"{"path":"a.swift"}"#,
            resultSummary: nil,
            isSubagent: true,
            parentToolCallId: "parent-1",
            startedAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 1),
            durationMs: nil
        )
        XCTAssertEqual(record.id, "call-1")
        XCTAssertEqual(record.name, "read_file")
        XCTAssertEqual(record.status, .running)
        XCTAssertTrue(record.isSubagent)
        XCTAssertEqual(record.parentToolCallId, "parent-1")
    }

    func testPlanSnapshotConstruction() {
        let plan = PlanSnapshot(items: [
            PlanItem(id: "0", content: "Inspect", status: .completed),
            PlanItem(id: "1", content: "Implement", status: .inProgress),
            PlanItem(id: "2", content: "Test", status: .pending),
        ])
        XCTAssertEqual(plan.items.count, 3)
        XCTAssertEqual(plan.items[0].status, .completed)
        XCTAssertEqual(plan.items[1].content, "Implement")
    }

    func testAgentProfileConstruction() {
        let profile = AgentProfile(
            name: "my-agent",
            description: "Helps with reviews",
            model: "grok-build",
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: ["custom": "value"],
            promptBody: "You are helpful.",
            source: .user,
            filePath: "/Users/me/.grok/agents/my-agent.md",
            isEditable: true,
            parseError: nil
        )
        XCTAssertEqual(profile.name, "my-agent")
        XCTAssertEqual(profile.source, .user)
        XCTAssertTrue(profile.isEditable)
        XCTAssertEqual(profile.extraFrontmatter["custom"], "value")
    }

    func testAppSettingsDefaultsShape() {
        let settings = AppSettings(
            grokBinaryPath: nil,
            defaultCwd: "/Users/me/Projects",
            defaultModel: nil,
            defaultAgentName: nil,
            autoApproveTools: true,
            useAcpStdio: true,
            debugLogging: false,
            setupCompleted: false,
            lastFolderPickerPath: nil
        )
        XCTAssertNil(settings.grokBinaryPath)
        XCTAssertTrue(settings.autoApproveTools)
        XCTAssertTrue(settings.useAcpStdio)
        XCTAssertFalse(settings.debugLogging)
        XCTAssertFalse(settings.setupCompleted)
    }

    func testAuthSnapshotConstruction() {
        let checkedAt = Date(timeIntervalSince1970: 1_720_000_000)
        let snapshot = AuthSnapshot(
            status: .notAuthenticated,
            detailMessage: nil,
            checkedAt: checkedAt,
            usernameOrHint: nil
        )
        XCTAssertEqual(snapshot.status, .notAuthenticated)
        XCTAssertEqual(snapshot.checkedAt, checkedAt)
    }

    // MARK: - Codable readiness (round-trip without prescribing keys)

    func testSessionStatusIsCodable() throws {
        try assertRoundTrip(SessionStatus.idle)
        try assertRoundTrip(SessionStatus.streaming)
    }

    func testMessageIsCodable() throws {
        let message = Message(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            role: .assistant,
            content: "streamed",
            createdAt: Date(timeIntervalSince1970: 100),
            isStreaming: false
        )
        try assertRoundTrip(message)
    }

    func testSessionIsCodable() throws {
        let session = Session(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
            grokSessionId: "grok-1",
            title: "Fix auth flow",
            cwd: "/Users/me/Projects/app",
            agentName: "code-review",
            model: "grok-build",
            transport: .acp,
            status: .idle,
            messages: [
                Message(
                    id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!,
                    role: .user,
                    content: "hi",
                    createdAt: Date(timeIntervalSince1970: 10),
                    isStreaming: false
                ),
            ],
            toolCalls: [],
            thoughtText: "",
            plan: PlanSnapshot(items: [
                PlanItem(id: "1", content: "Do work", status: .pending),
            ]),
            createdAt: Date(timeIntervalSince1970: 1),
            updatedAt: Date(timeIntervalSince1970: 2),
            hasSentFirstPrompt: true
        )
        try assertRoundTrip(session)
    }

    func testAgentProfileIsCodable() throws {
        let profile = AgentProfile(
            name: "reviewer",
            description: nil,
            model: nil,
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: [:],
            promptBody: "",
            source: .builtIn,
            filePath: nil,
            isEditable: false,
            parseError: nil
        )
        try assertRoundTrip(profile)
    }

    func testAppSettingsIsCodable() throws {
        let settings = AppSettings(
            grokBinaryPath: "/usr/local/bin/grok",
            defaultCwd: "/tmp",
            defaultModel: "grok-build",
            defaultAgentName: "default",
            autoApproveTools: false,
            useAcpStdio: false,
            debugLogging: true,
            setupCompleted: true,
            lastFolderPickerPath: "/tmp"
        )
        try assertRoundTrip(settings)
    }

    // MARK: - Helpers

    private func assertRoundTrip<T: Codable & Equatable>(
        _ value: T,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(value)
        let decoded = try decoder.decode(T.self, from: data)
        XCTAssertEqual(decoded, value, file: file, line: line)
    }
}

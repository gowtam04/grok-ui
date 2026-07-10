import XCTest
import GrokDomain

/// Phase 1 exhaustiveness / Equatable smoke tests for `StreamEvent`.
/// Cases mirror `docs/architecture/component-design.md` Interface detail: StreamEvent.
final class StreamEventTests: XCTestCase {

    func testStreamEventCasesAreEquatable() {
        XCTAssertEqual(
            StreamEvent.agentMessageChunk("hi"),
            StreamEvent.agentMessageChunk("hi")
        )
        XCTAssertNotEqual(
            StreamEvent.agentMessageChunk("hi"),
            StreamEvent.agentMessageChunk("bye")
        )

        XCTAssertEqual(
            StreamEvent.agentThoughtChunk("thinking"),
            StreamEvent.agentThoughtChunk("thinking")
        )
        XCTAssertEqual(StreamEvent.turnStarted, StreamEvent.turnStarted)
        XCTAssertEqual(StreamEvent.turnComplete, StreamEvent.turnComplete)
        XCTAssertEqual(StreamEvent.warning("fallback"), StreamEvent.warning("fallback"))
        XCTAssertEqual(StreamEvent.failed("boom"), StreamEvent.failed("boom"))
        XCTAssertNotEqual(StreamEvent.failed("a"), StreamEvent.failed("b"))
    }

    func testTransportEventEquality() {
        XCTAssertEqual(StreamEvent.transport(.acp), StreamEvent.transport(.acp))
        XCTAssertEqual(
            StreamEvent.transport(.streamingJson),
            StreamEvent.transport(.streamingJson)
        )
        XCTAssertNotEqual(StreamEvent.transport(.acp), StreamEvent.transport(.streamingJson))
    }

    func testToolCallEventsCarryRecords() {
        let record = ToolCallRecord(
            id: "tc-1",
            name: "bash",
            status: .pending,
            argumentsSummary: "ls",
            resultSummary: nil,
            isSubagent: false,
            parentToolCallId: nil,
            startedAt: nil,
            updatedAt: nil,
            durationMs: nil
        )
        let event = StreamEvent.toolCall(record)
        let update = StreamEvent.toolCallUpdate(
            ToolCallRecord(
                id: "tc-1",
                name: "bash",
                status: .complete,
                argumentsSummary: "ls",
                resultSummary: "ok",
                isSubagent: false,
                parentToolCallId: nil,
                startedAt: nil,
                updatedAt: nil,
                durationMs: 12
            )
        )

        XCTAssertEqual(event, StreamEvent.toolCall(record))
        XCTAssertNotEqual(event, update)
    }

    func testPlanEventEquality() {
        let plan = PlanSnapshot(items: [
            PlanItem(id: "1", content: "Step one", status: .pending),
            PlanItem(id: "2", content: "Step two", status: .inProgress),
        ])
        XCTAssertEqual(StreamEvent.plan(plan), StreamEvent.plan(plan))
        XCTAssertNotEqual(
            StreamEvent.plan(plan),
            StreamEvent.plan(PlanSnapshot(items: []))
        )
    }

    func testAllCasesAreDistinctInSwitch() {
        let samples: [StreamEvent] = [
            .agentMessageChunk("m"),
            .agentThoughtChunk("t"),
            .toolCall(
                ToolCallRecord(
                    id: "id",
                    name: "tool",
                    status: .running,
                    argumentsSummary: nil,
                    resultSummary: nil,
                    isSubagent: false,
                    parentToolCallId: nil,
                    startedAt: nil,
                    updatedAt: nil,
                    durationMs: nil
                )
            ),
            .toolCallUpdate(
                ToolCallRecord(
                    id: "id",
                    name: "tool",
                    status: .error,
                    argumentsSummary: nil,
                    resultSummary: "fail",
                    isSubagent: true,
                    parentToolCallId: "parent",
                    startedAt: nil,
                    updatedAt: nil,
                    durationMs: nil
                )
            ),
            .plan(PlanSnapshot(items: [])),
            .turnStarted,
            .turnComplete,
            .permissionRequest(
                PermissionRequest(id: "p1", toolName: "bash", detail: "run ls")
            ),
            .transport(.acp),
            .warning("fell back"),
            .failed("rpc error"),
        ]

        // Exhaustive switch: adding a case without updating this switch is a compile error.
        for event in samples {
            switch event {
            case .agentMessageChunk:
                break
            case .agentThoughtChunk:
                break
            case .toolCall:
                break
            case .toolCallUpdate:
                break
            case .plan:
                break
            case .turnStarted:
                break
            case .turnComplete:
                break
            case .permissionRequest:
                break
            case .transport:
                break
            case .warning:
                break
            case .failed:
                break
            }
        }

        XCTAssertEqual(samples.count, 11)
    }
}

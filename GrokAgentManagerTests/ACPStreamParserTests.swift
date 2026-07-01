import XCTest
@testable import GrokAgentManager

/// Phase 5 contract: `ACPStreamParser` classifies JSON-RPC lines and maps `session/update` payloads to `StreamEvent`s.
final class ACPStreamParserTests: XCTestCase {

    private let parser = ACPStreamParser()
    private let decoder = JSONDecoder()

    // MARK: - Response classification

    func testParseLineRecognizesInitializeResponse() {
        let line = #"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1}}"#

        let result = parser.parseLine(line)

        guard case .response(let id, let rawData) = result else {
            return XCTFail("Expected response, got \(result)")
        }

        XCTAssertEqual(id, .int(1))

        let decoded = try? decoder.decode(
            ACPJSONRPCResponse<InitializeResult>.self,
            from: rawData
        )
        XCTAssertEqual(decoded?.result.protocolVersion, 1)
    }

    func testParseLineRecognizesSessionNewResponse() {
        let line = #"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"sess-abc"}}"#

        let result = parser.parseLine(line)

        guard case .response(let id, let rawData) = result else {
            return XCTFail("Expected response, got \(result)")
        }

        XCTAssertEqual(id, .int(2))

        let decoded = try? decoder.decode(
            ACPJSONRPCResponse<SessionNewResult>.self,
            from: rawData
        )
        XCTAssertEqual(decoded?.result.sessionId, "sess-abc")
    }

    func testParseLineRecognizesSessionPromptResponse() {
        let line = #"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}"#

        let result = parser.parseLine(line)

        guard case .response(let id, let rawData) = result else {
            return XCTFail("Expected response, got \(result)")
        }

        XCTAssertEqual(id, .int(3))

        let decoded = try? decoder.decode(
            ACPJSONRPCResponse<SessionPromptResult>.self,
            from: rawData
        )
        XCTAssertEqual(decoded?.result.stopReason, "end_turn")
    }

    func testParseLineRecognizesRPCError() {
        let line = #"{"jsonrpc":"2.0","id":4,"error":{"code":-32600,"message":"Invalid Request"}}"#

        let result = parser.parseLine(line)

        guard case .error(let id, let error) = result else {
            return XCTFail("Expected error, got \(result)")
        }

        XCTAssertEqual(id, .int(4))
        XCTAssertEqual(error.code, -32600)
        XCTAssertEqual(error.message, "Invalid Request")
    }

    func testParseLineRecognizesIncomingPermissionRequest() {
        let line = """
        {"jsonrpc":"2.0","id":5,"method":"session/request_permission","params":{"sessionId":"sess-1","toolCall":{"toolCallId":"tc-1","tool":"Bash","title":"Run ls"},"options":[{"optionId":"allow-once","name":"Allow once","kind":"allow_once"}]}}
        """

        let result = parser.parseLine(line)

        guard case .request(let id, let method, _) = result else {
            return XCTFail("Expected request, got \(result)")
        }

        XCTAssertEqual(id, .int(5))
        XCTAssertEqual(method, "session/request_permission")
    }

    func testParseLineRecognizesSessionUpdateNotification() {
        let line = """
        {"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"sess-1","update":{"sessionUpdate":"agent_message_chunk","text":"Hi"}}}
        """

        let result = parser.parseLine(line)

        guard case .notification(let method, let notification) = result else {
            return XCTFail("Expected notification, got \(result)")
        }

        XCTAssertEqual(method, "session/update")
        XCTAssertEqual(notification.sessionId, "sess-1")
        XCTAssertEqual(notification.update.sessionUpdate, "agent_message_chunk")
        XCTAssertEqual(notification.update.text, "Hi")
    }

    func testParseLineIgnoresEmptyLine() {
        XCTAssertEqual(parser.parseLine(""), .ignored)
        XCTAssertEqual(parser.parseLine("   "), .ignored)
    }

    func testParseLineMarksMalformedJSON() {
        let line = "not-json"

        guard case .malformed(let badLine) = parser.parseLine(line) else {
            return XCTFail("Expected malformed result")
        }

        XCTAssertEqual(badLine, line)
    }

    // MARK: - Stream event mapping

    func testStreamEventsMapsAgentMessageChunk() {
        let notification = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "agent_message_chunk",
                text: "Hello",
                tool: nil,
                title: nil,
                status: nil,
                toolCallId: nil,
                result: nil
            )
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: notification),
            [.messageChunk("Hello")]
        )
    }

    func testParseLineRecognizesGrok077ContentBlockMessageChunk() {
        let line = """
        {"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"sess-1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"hello world"}}}}
        """

        let result = parser.parseLine(line)

        guard case .notification(let method, let notification) = result else {
            return XCTFail("Expected notification, got \(result)")
        }

        XCTAssertEqual(method, "session/update")
        XCTAssertEqual(notification.update.resolvedChunkText, "hello world")
        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: notification),
            [.messageChunk("hello world")]
        )
    }

    func testStreamEventsMapsGrok077ContentBlockThoughtChunk() {
        let notification = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "agent_thought_chunk",
                content: ACPContentBlock(type: "text", text: "Thinking"),
                tool: nil,
                title: nil,
                status: nil,
                toolCallId: nil,
                result: nil
            )
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: notification),
            [.thoughtChunk("Thinking")]
        )
    }

    func testStreamEventsPreservesWhitespaceOnlyMessageChunks() {
        let notification = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "agent_message_chunk",
                content: ACPContentBlock(type: "text", text: " "),
                tool: nil,
                title: nil,
                status: nil,
                toolCallId: nil,
                result: nil
            )
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: notification),
            [.messageChunk(" ")]
        )
    }

    func testStreamEventsSkipsTrulyEmptyContentBlockChunks() {
        let notification = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "agent_message_chunk",
                content: ACPContentBlock(type: "text", text: ""),
                tool: nil,
                title: nil,
                status: nil,
                toolCallId: nil,
                result: nil
            )
        )

        XCTAssertEqual(ACPStreamParser.streamEvents(from: notification), [])
    }

    func testResolvedChunkTextPreservesLeadingSpacesInContentBlocks() {
        let notification = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "agent_message_chunk",
                content: ACPContentBlock(type: "text", text: " world"),
                tool: nil,
                title: nil,
                status: nil,
                toolCallId: nil,
                result: nil
            )
        )

        XCTAssertEqual(notification.update.resolvedChunkText, " world")
        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: notification),
            [.messageChunk(" world")]
        )
    }

    func testStreamEventsMapsAgentThoughtChunk() {
        let notification = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "agent_thought_chunk",
                text: "Thinking…",
                tool: nil,
                title: nil,
                status: nil,
                toolCallId: nil,
                result: nil
            )
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: notification),
            [.thoughtChunk("Thinking…")]
        )
    }

    func testStreamEventsMapsToolCallAndPlan() {
        let toolCall = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "tool_call",
                tool: "read_file",
                title: "Reading file",
                status: "pending",
                toolCallId: "tc-1",
                arguments: "path: README.md"
            )
        )
        let plan = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "plan",
                items: [
                    ACPPlanItem(content: "Inspect repo", text: nil, status: "pending"),
                    ACPPlanItem(content: "Write tests", text: nil, status: "in_progress"),
                ]
            )
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: toolCall),
            [
                .toolCall(
                    ToolCallPayload(
                        grokToolCallId: "tc-1",
                        toolName: "read_file",
                        title: "Reading file",
                        status: .pending,
                        inputSummary: "path: README.md",
                        isSubagent: false
                    )
                ),
            ]
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: plan),
            [
                .plan([
                    PlanPayload(content: "Inspect repo", status: .pending),
                    PlanPayload(content: "Write tests", status: .in_progress),
                ]),
            ]
        )
    }

    func testStreamEventsMapsToolCallUpdate() {
        let update = SessionUpdateNotification(
            sessionId: "sess-1",
            update: SessionUpdatePayload(
                sessionUpdate: "tool_call_update",
                status: "completed",
                toolCallId: "tc-abc",
                result: "Read 42 lines from README.md"
            )
        )

        XCTAssertEqual(
            ACPStreamParser.streamEvents(from: update),
            [
                .toolCallUpdate(
                    ToolCallUpdatePayload(
                        grokToolCallId: "tc-abc",
                        status: .completed,
                        outputSummary: "Read 42 lines from README.md",
                        title: nil
                    )
                ),
            ]
        )
    }

    // MARK: - Spawn arguments

    func testBuildSpawnArgumentsIncludesModelAndAutoApprove() {
        XCTAssertEqual(
            ACPTransport.buildSpawnArguments(model: "grok-build", autoApprove: true),
            ["agent", "--always-approve", "--model", "grok-build", "stdio"]
        )
    }

    func testBuildSpawnArgumentsOmitsFlagsWhenDisabled() {
        XCTAssertEqual(
            ACPTransport.buildSpawnArguments(model: "", autoApprove: false),
            ["agent", "stdio"]
        )
    }
}
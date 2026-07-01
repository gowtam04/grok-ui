import XCTest
@testable import GrokAgentManager

/// Phase 5 contract: `ACPMessage` Codable types encode/decode JSON-RPC envelopes for grok ACP stdio.
final class ACPMessageTests: XCTestCase {

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private let decoder = JSONDecoder()

    // MARK: - session/new request encoding

    func testEncodeSessionNewRequestIncludesCwdMcpServersAndAgentProfileMeta() throws {
        let params = SessionNewParams(
            cwd: "/Users/dev/myproject",
            mcpServers: [],
            meta: SessionNewMeta(agentProfile: "my-agent")
        )
        let request = ACPJSONRPCRequest(
            id: .int(1),
            method: "session/new",
            params: params
        )

        let data = try encoder.encode(request)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["jsonrpc"] as? String, "2.0")
        XCTAssertEqual(json["id"] as? Int, 1)
        XCTAssertEqual(json["method"] as? String, "session/new")

        let encodedParams = try XCTUnwrap(json["params"] as? [String: Any])
        XCTAssertEqual(encodedParams["cwd"] as? String, "/Users/dev/myproject")
        XCTAssertEqual(encodedParams["mcpServers"] as? [String], [])

        let meta = try XCTUnwrap(encodedParams["_meta"] as? [String: Any])
        XCTAssertEqual(meta["agentProfile"] as? String, "my-agent")
    }

    func testEncodeSessionNewRequestMatchesCanonicalFixtureShape() throws {
        let request = ACPJSONRPCRequest(
            id: .int(1),
            method: "session/new",
            params: SessionNewParams(
                cwd: "/path",
                mcpServers: [],
                meta: SessionNewMeta(agentProfile: "my-agent")
            )
        )

        let data = try encoder.encode(request)
        let jsonString = String(data: data, encoding: .utf8)

        XCTAssertEqual(
            jsonString,
            #"{"id":1,"jsonrpc":"2.0","method":"session/new","params":{"_meta":{"agentProfile":"my-agent"},"cwd":"/path","mcpServers":[]}}"#
        )
    }

    // MARK: - session/new response decoding

    func testDecodeSessionNewResponseExtractsSessionId() throws {
        let fixture = """
        {"jsonrpc":"2.0","id":1,"result":{"sessionId":"grok-sess-abc-123"}}
        """

        let response = try decoder.decode(
            ACPJSONRPCResponse<SessionNewResult>.self,
            from: Data(fixture.utf8)
        )

        XCTAssertEqual(response.jsonrpc, "2.0")
        XCTAssertEqual(response.id, .int(1))
        XCTAssertEqual(response.result.sessionId, "grok-sess-abc-123")
    }

    // MARK: - session/update notification decoding

    func testDecodeSessionUpdateNotificationWithToolCallUpdate() throws {
        let fixture = """
        {
          "jsonrpc": "2.0",
          "method": "session/update",
          "params": {
            "sessionId": "sess-uuid-123",
            "update": {
              "sessionUpdate": "tool_call_update",
              "toolCallId": "tc-abc",
              "status": "completed",
              "result": "Read 42 lines from README.md"
            }
          }
        }
        """

        let notification = try decoder.decode(ACPNotification.self, from: Data(fixture.utf8))

        XCTAssertEqual(notification.jsonrpc, "2.0")
        XCTAssertEqual(notification.method, "session/update")
        XCTAssertEqual(notification.params.sessionId, "sess-uuid-123")
        XCTAssertEqual(notification.params.update.sessionUpdate, "tool_call_update")
        XCTAssertEqual(notification.params.update.toolCallId, "tc-abc")
        XCTAssertEqual(notification.params.update.status, "completed")
        XCTAssertEqual(notification.params.update.result, "Read 42 lines from README.md")
    }

    // MARK: - session/prompt response decoding

    func testDecodeSessionPromptResultWithEndTurnStopReason() throws {
        let fixture = """
        {"jsonrpc":"2.0","id":1,"result":{"stopReason":"end_turn"}}
        """

        let response = try decoder.decode(
            ACPJSONRPCResponse<SessionPromptResult>.self,
            from: Data(fixture.utf8)
        )

        XCTAssertEqual(response.jsonrpc, "2.0")
        XCTAssertEqual(response.id, .int(1))
        XCTAssertEqual(response.result.stopReason, "end_turn")
    }

    // MARK: - JSON-RPC envelope id correlation

    func testRequestEnvelopeRoundTripPreservesId() throws {
        let original = ACPJSONRPCRequest(
            id: .int(42),
            method: "session/new",
            params: SessionNewParams(
                cwd: "/tmp/project",
                mcpServers: [],
                meta: nil
            )
        )

        let data = try encoder.encode(original)
        let roundTripped = try decoder.decode(
            ACPJSONRPCRequest<SessionNewParams>.self,
            from: data
        )

        XCTAssertEqual(roundTripped.jsonrpc, "2.0")
        XCTAssertEqual(roundTripped.id, .int(42))
        XCTAssertEqual(roundTripped.method, "session/new")
        XCTAssertEqual(roundTripped.params.cwd, "/tmp/project")
        XCTAssertEqual(roundTripped.params.mcpServers, [])
        XCTAssertNil(roundTripped.params.meta)
    }

    func testResponseEnvelopeIdCorrelatesWithRequestId() throws {
        let correlatedId = ACPJSONRPCID.int(7)
        let request = ACPJSONRPCRequest(
            id: correlatedId,
            method: "session/new",
            params: SessionNewParams(
                cwd: "/tmp/project",
                mcpServers: [],
                meta: nil
            )
        )
        let responseFixture = """
        {"jsonrpc":"2.0","id":7,"result":{"stopReason":"end_turn"}}
        """

        let requestData = try encoder.encode(request)
        let requestJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: requestData) as? [String: Any])
        let response = try decoder.decode(
            ACPJSONRPCResponse<SessionPromptResult>.self,
            from: Data(responseFixture.utf8)
        )

        XCTAssertEqual(requestJSON["id"] as? Int, 7)
        XCTAssertEqual(response.id, correlatedId)
        XCTAssertEqual(response.id, request.id)
        XCTAssertEqual(response.result.stopReason, "end_turn")
    }

    func testStringIdEnvelopeRoundTripPreservesCorrelation() throws {
        let request = ACPJSONRPCRequest(
            id: .string("req-correlation-token"),
            method: "session/new",
            params: SessionNewParams(
                cwd: "/path",
                mcpServers: [],
                meta: SessionNewMeta(agentProfile: "reviewer")
            )
        )

        let data = try encoder.encode(request)
        let roundTripped = try decoder.decode(
            ACPJSONRPCRequest<SessionNewParams>.self,
            from: data
        )

        XCTAssertEqual(roundTripped.id, .string("req-correlation-token"))
    }
}
import XCTest
import GrokBridge
import GrokDomain

/// Phase 4 tests: ACP JSON-RPC `session/update` notifications → `StreamEvent`
/// via pure `ACPEventMapper`.
///
/// Wire format locked from live spike (`docs/progress/phase-4-acp-spike.md`,
/// grok 0.2.93) and the public ACP schema (sessionUpdate discriminator).
/// Spike is authoritative where generic docs diverge.
///
/// Full notification line (NDJSON on stdout):
/// ```
/// {"jsonrpc":"2.0","method":"session/update","params":{
///   "sessionId":"…",
///   "update":{
///     "sessionUpdate":"agent_message_chunk",
///     "content":{"type":"text","text":"hi"}
///   }
/// }}
/// ```
///
/// Public surface under test (contract for implementers):
///
/// ```
/// // Packages/GrokBridge/Sources/GrokBridge/ACP/ACPEventMapper.swift
///
/// public enum ACPEventMapper {
///     /// Map one stdout NDJSON JSON-RPC line to a domain event.
///     /// - Parses a full JSON-RPC 2.0 object (notification or error response).
///     /// - Returns `nil` for blank/whitespace lines, non-JSON, non-notifications
///       that are not mappable errors, unknown methods, ignored update types,
///       or known types missing required payload fields.
///     /// - Does **not** emit `.turnStarted` / `.turnComplete` / `.transport`
///       (ACPClient / SessionRuntime owns those — prompt result `stopReason`
///       is handled at the client layer, not here).
///     /// - Never throws — never fail the stream on one bad line.
///     public static func mapLine(_ line: String) -> StreamEvent?
///
///     /// Map an already-decoded JSON-RPC notification (`method` + `params`).
///     /// Prefer this when `JSONRPCConnection` has already split the envelope.
///     /// Same mapping rules as `mapLine` for `method == "session/update"`.
///     /// Returns `nil` for unknown methods / ignored updates / bad params.
///     public static func mapNotification(
///         method: String,
///         params: [String: Any]?
///     ) -> StreamEvent?
/// }
/// ```
///
/// Mapping table (v1, spike + ACP schema):
/// | `sessionUpdate`               | → `StreamEvent`                          |
/// |-------------------------------|------------------------------------------|
/// | `agent_message_chunk`         | `.agentMessageChunk(content.text)`       |
/// | `agent_thought_chunk`         | `.agentThoughtChunk(content.text)`       |
/// | `tool_call`                   | `.toolCall(ToolCallRecord…)`             |
/// | `tool_call_update`            | `.toolCallUpdate(ToolCallRecord…)`       |
/// | `plan`                        | `.plan(PlanSnapshot…)`                   |
/// | `user_message_chunk`          | ignore (`nil`)                           |
/// | `available_commands_update`   | ignore (`nil`)                           |
/// | `current_mode_update` etc.    | ignore (`nil`)                           |
/// | unknown                       | ignore (`nil`)                           |
///
/// Extra `mapLine` paths:
/// | Line shape | → |
/// | JSON-RPC response with `"error": { "message": "…" }` | `.failed(message)` |
/// | JSON-RPC success response (`result`) | ignore (`nil`) — client maps `stopReason` |
/// | Vendor notifications (`_x.ai/*`, etc.) | ignore (`nil`) |
///
/// ToolCallRecord field mapping (ACP → domain):
/// | Domain field | ACP source |
/// | id | `toolCallId` (required) |
/// | name | `title` (required on `tool_call`; optional on update — use `""` if missing) |
/// | status | map ACP status → `ToolCallStatus` (see below); default `.pending` on `tool_call`, `.running` on update when omitted |
/// | argumentsSummary | compact string of `rawInput` if present (JSON fragment or string); else `nil` |
/// | resultSummary | compact string of `rawOutput` if present; else `nil` |
/// | isSubagent | `false` unless `_meta.isSubagent == true` (bool) |
/// | parentToolCallId | `_meta.parentToolCallId` string if present |
/// | startedAt / updatedAt / durationMs | always `nil` (mapper does not invent clocks) |
///
/// ACP `ToolCallStatus` → domain `ToolCallStatus`:
/// | ACP | Domain |
/// | `pending` | `.pending` |
/// | `in_progress` | `.running` |
/// | `completed` | `.complete` |
/// | `failed` | `.error` |
/// | unknown / missing | defaults above |
///
/// Plan mapping:
/// | Domain | ACP |
/// | `PlanSnapshot.items` | `entries` array (wholesale replace) |
/// | `PlanItem.id` | stable string index `"0"`, `"1"`, … (ACP entries have no id) |
/// | `PlanItem.content` | `content` |
/// | `PlanItem.status` | `pending`→`.pending`, `in_progress`→`.inProgress`, `completed`→`.completed`; unknown→`.pending` |
/// | `priority` | ignored for domain v1 |
///
/// Notes:
/// - Only `content.type == "text"` chunks yield text; non-text content → `nil`.
/// - Empty-string `text` still maps (preserve fidelity).
/// - `sessionId` is not carried on `StreamEvent` (runtime tracks session).
/// - Malformed `params` / missing `update` → `nil`.
final class ACPEventMapperTests: XCTestCase {

    // MARK: - agent_message_chunk / agent_thought_chunk

    func testMapLineAgentMessageChunk() {
        let line = sessionUpdateLine(
            sessionUpdate: "agent_message_chunk",
            updateFields: #" "content":{"type":"text","text":"hi"} "#
        )
        XCTAssertEqual(
            ACPEventMapper.mapLine(line),
            StreamEvent.agentMessageChunk("hi")
        )
    }

    func testMapLineAgentThoughtChunk() {
        let line = sessionUpdateLine(
            sessionUpdate: "agent_thought_chunk",
            updateFields: #" "content":{"type":"text","text":"The"} "#
        )
        XCTAssertEqual(
            ACPEventMapper.mapLine(line),
            StreamEvent.agentThoughtChunk("The")
        )
    }

    func testMapLineAgentThoughtChunkPreservesLeadingSpace() {
        let line = sessionUpdateLine(
            sessionUpdate: "agent_thought_chunk",
            updateFields: #" "content":{"type":"text","text":" user"} "#
        )
        XCTAssertEqual(
            ACPEventMapper.mapLine(line),
            StreamEvent.agentThoughtChunk(" user")
        )
    }

    func testMapLineEmptyStringTextStillEmitsChunk() {
        XCTAssertEqual(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "agent_message_chunk",
                    updateFields: #" "content":{"type":"text","text":""} "#
                )
            ),
            StreamEvent.agentMessageChunk("")
        )
        XCTAssertEqual(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "agent_thought_chunk",
                    updateFields: #" "content":{"type":"text","text":""} "#
                )
            ),
            StreamEvent.agentThoughtChunk("")
        )
    }

    func testMapLineChunkMissingOrNonTextContentReturnsNil() {
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "agent_message_chunk",
                    updateFields: #" "content":{"type":"image","data":"…","mimeType":"image/png"} "#
                )
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "agent_message_chunk",
                    updateFields: " "
                )
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "agent_thought_chunk",
                    updateFields: #" "content":{"type":"text"} "#
                )
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "agent_message_chunk",
                    updateFields: #" "content":{"type":"text","text":42} "#
                )
            )
        )
    }

    // MARK: - tool_call / tool_call_update

    func testMapLineToolCallMinimal() {
        let line = sessionUpdateLine(
            sessionUpdate: "tool_call",
            updateFields: #" "toolCallId":"tc-1","title":"bash" "#
        )
        let event = ACPEventMapper.mapLine(line)
        guard case .toolCall(let record) = event else {
            return XCTFail("expected toolCall, got \(String(describing: event))")
        }
        XCTAssertEqual(record.id, "tc-1")
        XCTAssertEqual(record.name, "bash")
        XCTAssertEqual(record.status, .pending)
        XCTAssertNil(record.argumentsSummary)
        XCTAssertNil(record.resultSummary)
        XCTAssertFalse(record.isSubagent)
        XCTAssertNil(record.parentToolCallId)
        XCTAssertNil(record.startedAt)
        XCTAssertNil(record.updatedAt)
        XCTAssertNil(record.durationMs)
    }

    func testMapLineToolCallWithStatusAndRawInput() {
        let line = sessionUpdateLine(
            sessionUpdate: "tool_call",
            updateFields: """
             "toolCallId":"tc-2","title":"Read file","status":"in_progress",\
            "kind":"read","rawInput":{"path":"/tmp/a.swift"} 
            """
        )
        let event = ACPEventMapper.mapLine(line)
        guard case .toolCall(let record) = event else {
            return XCTFail("expected toolCall, got \(String(describing: event))")
        }
        XCTAssertEqual(record.id, "tc-2")
        XCTAssertEqual(record.name, "Read file")
        XCTAssertEqual(record.status, .running)
        XCTAssertNotNil(record.argumentsSummary)
        XCTAssertTrue(
            record.argumentsSummary?.contains("/tmp/a.swift") == true,
            "argumentsSummary should include rawInput path: \(String(describing: record.argumentsSummary))"
        )
        XCTAssertNil(record.resultSummary)
    }

    func testMapLineToolCallStatusMapping() {
        let cases: [(String, ToolCallStatus)] = [
            ("pending", .pending),
            ("in_progress", .running),
            ("completed", .complete),
            ("failed", .error),
        ]
        for (acpStatus, expected) in cases {
            let line = sessionUpdateLine(
                sessionUpdate: "tool_call",
                updateFields:
                    #" "toolCallId":"tc-s","title":"t","status":"\#(acpStatus)" "#
            )
            guard case .toolCall(let record) = ACPEventMapper.mapLine(line) else {
                return XCTFail("expected toolCall for status \(acpStatus)")
            }
            XCTAssertEqual(record.status, expected, "ACP status \(acpStatus)")
        }
    }

    func testMapLineToolCallUpdateCompleteWithOutput() {
        let line = sessionUpdateLine(
            sessionUpdate: "tool_call_update",
            updateFields: """
             "toolCallId":"tc-1","status":"completed",\
            "title":"bash","rawOutput":"ok\\n" 
            """
        )
        let event = ACPEventMapper.mapLine(line)
        guard case .toolCallUpdate(let record) = event else {
            return XCTFail("expected toolCallUpdate, got \(String(describing: event))")
        }
        XCTAssertEqual(record.id, "tc-1")
        XCTAssertEqual(record.name, "bash")
        XCTAssertEqual(record.status, .complete)
        XCTAssertEqual(record.resultSummary, "ok\n")
    }

    func testMapLineToolCallUpdateMinimalIdOnly() {
        // Update may omit title/status; still emit a record with safe defaults.
        let line = sessionUpdateLine(
            sessionUpdate: "tool_call_update",
            updateFields: #" "toolCallId":"tc-1" "#
        )
        let event = ACPEventMapper.mapLine(line)
        guard case .toolCallUpdate(let record) = event else {
            return XCTFail("expected toolCallUpdate, got \(String(describing: event))")
        }
        XCTAssertEqual(record.id, "tc-1")
        XCTAssertEqual(record.name, "")
        XCTAssertEqual(record.status, .running)
    }

    func testMapLineToolCallMissingIdReturnsNil() {
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "tool_call",
                    updateFields: #" "title":"bash" "#
                )
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "tool_call_update",
                    updateFields: #" "status":"completed" "#
                )
            )
        )
    }

    func testMapLineToolCallSubagentMeta() {
        let line = sessionUpdateLine(
            sessionUpdate: "tool_call",
            updateFields: """
             "toolCallId":"tc-child","title":"sub-tool",\
            "_meta":{"isSubagent":true,"parentToolCallId":"tc-parent"} 
            """
        )
        guard case .toolCall(let record) = ACPEventMapper.mapLine(line) else {
            return XCTFail("expected toolCall")
        }
        XCTAssertTrue(record.isSubagent)
        XCTAssertEqual(record.parentToolCallId, "tc-parent")
    }

    // MARK: - plan

    func testMapLinePlanEntries() {
        let line = sessionUpdateLine(
            sessionUpdate: "plan",
            updateFields: """
             "entries":[\
            {"content":"Inspect AuthService","priority":"high","status":"completed"},\
            {"content":"Implement mapper","priority":"medium","status":"in_progress"},\
            {"content":"Write tests","priority":"low","status":"pending"}\
            ] 
            """
        )
        let event = ACPEventMapper.mapLine(line)
        guard case .plan(let snapshot) = event else {
            return XCTFail("expected plan, got \(String(describing: event))")
        }
        XCTAssertEqual(
            snapshot,
            PlanSnapshot(items: [
                PlanItem(id: "0", content: "Inspect AuthService", status: .completed),
                PlanItem(id: "1", content: "Implement mapper", status: .inProgress),
                PlanItem(id: "2", content: "Write tests", status: .pending),
            ])
        )
    }

    func testMapLinePlanEmptyEntries() {
        let line = sessionUpdateLine(
            sessionUpdate: "plan",
            updateFields: #" "entries":[] "#
        )
        XCTAssertEqual(
            ACPEventMapper.mapLine(line),
            StreamEvent.plan(PlanSnapshot(items: []))
        )
    }

    func testMapLinePlanMissingEntriesReturnsNil() {
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "plan",
                    updateFields: " "
                )
            )
        )
    }

    // MARK: - ignored sessionUpdate types

    func testMapLineUserMessageChunkIgnored() {
        let line = sessionUpdateLine(
            sessionUpdate: "user_message_chunk",
            updateFields: #" "content":{"type":"text","text":"hello"} "#
        )
        XCTAssertNil(ACPEventMapper.mapLine(line))
    }

    func testMapLineAvailableCommandsUpdateIgnored() {
        let line = sessionUpdateLine(
            sessionUpdate: "available_commands_update",
            updateFields: #" "availableCommands":[{"name":"help","description":"Help"}] "#
        )
        XCTAssertNil(ACPEventMapper.mapLine(line))
    }

    func testMapLineUnknownSessionUpdateIgnored() {
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "current_mode_update",
                    updateFields: #" "currentModeId":"code" "#
                )
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "config_option_update",
                    updateFields: #" "configOptions":[] "#
                )
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                sessionUpdateLine(
                    sessionUpdate: "future_custom_update",
                    updateFields: #" "payload":true "#
                )
            )
        )
    }

    // MARK: - non-session/update lines / errors

    func testMapLineJSONRPCErrorResponseMapsToFailed() {
        let line =
            #"{"jsonrpc":"2.0","id":3,"error":{"code":-32000,"message":"session not found"}}"#
        XCTAssertEqual(
            ACPEventMapper.mapLine(line),
            StreamEvent.failed("session not found")
        )
    }

    func testMapLineJSONRPCErrorMissingMessageUsesFallback() {
        let line = #"{"jsonrpc":"2.0","id":1,"error":{"code":-32600}}"#
        let event = ACPEventMapper.mapLine(line)
        guard case .failed(let message) = event else {
            return XCTFail("expected failed, got \(String(describing: event))")
        }
        XCTAssertFalse(message.isEmpty)
    }

    func testMapLineSuccessResponseIgnored() {
        // session/prompt result — client maps stopReason → turnComplete, not the mapper.
        let line =
            #"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}"#
        XCTAssertNil(ACPEventMapper.mapLine(line))
    }

    func testMapLineVendorAndUnknownMethodsIgnored() {
        XCTAssertNil(
            ACPEventMapper.mapLine(
                #"{"jsonrpc":"2.0","method":"_x.ai/turn_completed","params":{}}"#
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                #"{"jsonrpc":"2.0","method":"session/cancel","params":{"sessionId":"s"}}"#
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                #"{"jsonrpc":"2.0","method":"initialize","params":{}}"#
            )
        )
    }

    func testMapLineBlankInvalidAndMissingUpdateReturnNil() {
        XCTAssertNil(ACPEventMapper.mapLine(""))
        XCTAssertNil(ACPEventMapper.mapLine("   "))
        XCTAssertNil(ACPEventMapper.mapLine("\t\n"))
        XCTAssertNil(ACPEventMapper.mapLine("not-json"))
        XCTAssertNil(ACPEventMapper.mapLine("{"))
        XCTAssertNil(
            ACPEventMapper.mapLine(
                #"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s"}}"#
            )
        )
        XCTAssertNil(
            ACPEventMapper.mapLine(
                #"{"jsonrpc":"2.0","method":"session/update","params":null}"#
            )
        )
    }

    func testMapLineTrimsSurroundingWhitespace() {
        let inner = sessionUpdateLine(
            sessionUpdate: "agent_message_chunk",
            updateFields: #" "content":{"type":"text","text":"x"} "#
        )
        let padded = "  \(inner)  \n"
        XCTAssertEqual(
            ACPEventMapper.mapLine(padded),
            StreamEvent.agentMessageChunk("x")
        )
    }

    // MARK: - mapNotification (decoded envelope)

    func testMapNotificationAgentMessageChunk() {
        let params: [String: Any] = [
            "sessionId": "sess-1",
            "update": [
                "sessionUpdate": "agent_message_chunk",
                "content": ["type": "text", "text": "hi"],
            ] as [String: Any],
        ]
        XCTAssertEqual(
            ACPEventMapper.mapNotification(method: "session/update", params: params),
            StreamEvent.agentMessageChunk("hi")
        )
    }

    func testMapNotificationUnknownMethodReturnsNil() {
        XCTAssertNil(
            ACPEventMapper.mapNotification(method: "session/prompt", params: [:])
        )
        XCTAssertNil(
            ACPEventMapper.mapNotification(method: "_x.ai/turn_completed", params: [:])
        )
        let missingParams: [String: Any]? = nil
        XCTAssertNil(
            ACPEventMapper.mapNotification(method: "session/update", params: missingParams)
        )
    }

    func testMapNotificationUserMessageChunkIgnored() {
        let params: [String: Any] = [
            "sessionId": "sess-1",
            "update": [
                "sessionUpdate": "user_message_chunk",
                "content": ["type": "text", "text": "echo"],
            ] as [String: Any],
        ]
        XCTAssertNil(
            ACPEventMapper.mapNotification(method: "session/update", params: params)
        )
    }

    func testMapNotificationToolCallAndPlan() {
        let toolParams: [String: Any] = [
            "sessionId": "s",
            "update": [
                "sessionUpdate": "tool_call",
                "toolCallId": "tc-9",
                "title": "grep",
                "status": "pending",
            ] as [String: Any],
        ]
        guard case .toolCall(let record) =
            ACPEventMapper.mapNotification(method: "session/update", params: toolParams)
        else {
            return XCTFail("expected toolCall")
        }
        XCTAssertEqual(record.id, "tc-9")
        XCTAssertEqual(record.name, "grep")

        let planParams: [String: Any] = [
            "sessionId": "s",
            "update": [
                "sessionUpdate": "plan",
                "entries": [
                    [
                        "content": "Step A",
                        "priority": "medium",
                        "status": "pending",
                    ] as [String: Any],
                ],
            ] as [String: Any],
        ]
        XCTAssertEqual(
            ACPEventMapper.mapNotification(method: "session/update", params: planParams),
            StreamEvent.plan(
                PlanSnapshot(items: [
                    PlanItem(id: "0", content: "Step A", status: .pending),
                ])
            )
        )
    }

    // MARK: - Multi-chunk / mixed sequences

    func testMultiChunkThoughtThenMessage() {
        let lines = [
            sessionUpdateLine(
                sessionUpdate: "agent_thought_chunk",
                updateFields: #" "content":{"type":"text","text":"The"} "#
            ),
            sessionUpdateLine(
                sessionUpdate: "agent_thought_chunk",
                updateFields: #" "content":{"type":"text","text":" user"} "#
            ),
            sessionUpdateLine(
                sessionUpdate: "agent_message_chunk",
                updateFields: #" "content":{"type":"text","text":"hi"} "#
            ),
        ]
        let events: [StreamEvent] = lines.compactMap { ACPEventMapper.mapLine($0) }
        XCTAssertEqual(
            events,
            [
                .agentThoughtChunk("The"),
                .agentThoughtChunk(" user"),
                .agentMessageChunk("hi"),
            ]
        )
        XCTAssertFalse(events.contains(.turnStarted))
        XCTAssertFalse(events.contains(.turnComplete))
    }

    func testIgnoredTypesInterleavedDoNotBreakSequence() {
        let lines = [
            sessionUpdateLine(
                sessionUpdate: "agent_thought_chunk",
                updateFields: #" "content":{"type":"text","text":"plan"} "#
            ),
            sessionUpdateLine(
                sessionUpdate: "user_message_chunk",
                updateFields: #" "content":{"type":"text","text":"ignored"} "#
            ),
            sessionUpdateLine(
                sessionUpdate: "tool_call",
                updateFields: #" "toolCallId":"tc1","title":"bash","status":"pending" "#
            ),
            sessionUpdateLine(
                sessionUpdate: "available_commands_update",
                updateFields: #" "availableCommands":[] "#
            ),
            sessionUpdateLine(
                sessionUpdate: "agent_message_chunk",
                updateFields: #" "content":{"type":"text","text":"ok"} "#
            ),
            #"{"jsonrpc":"2.0","method":"_x.ai/turn_completed","params":{}}"#,
        ]
        let events: [StreamEvent] = lines.compactMap { ACPEventMapper.mapLine($0) }
        XCTAssertEqual(events.count, 3)
        XCTAssertEqual(events[0], .agentThoughtChunk("plan"))
        guard case .toolCall(let record) = events[1] else {
            return XCTFail("expected toolCall at index 1")
        }
        XCTAssertEqual(record.id, "tc1")
        XCTAssertEqual(events[2], .agentMessageChunk("ok"))
    }

    // MARK: - Fixture files (Fixtures/acp/*.ndjson)

    func testFixtureMessageAndThoughtChunks() throws {
        let events = try mapFixture(named: "message_thought_chunks")
        XCTAssertEqual(
            events,
            [
                .agentThoughtChunk("The"),
                .agentThoughtChunk(" user"),
                .agentMessageChunk("Hel"),
                .agentMessageChunk("lo"),
            ]
        )
    }

    func testFixtureToolCallLifecycle() throws {
        let events = try mapFixture(named: "tool_call_lifecycle")
        XCTAssertEqual(events.count, 2)

        guard case .toolCall(let created) = events[0] else {
            return XCTFail("expected toolCall first")
        }
        XCTAssertEqual(created.id, "call_abc")
        XCTAssertEqual(created.name, "bash")
        XCTAssertEqual(created.status, .pending)
        XCTAssertEqual(created.argumentsSummary, "ls -la")

        guard case .toolCallUpdate(let updated) = events[1] else {
            return XCTFail("expected toolCallUpdate second")
        }
        XCTAssertEqual(updated.id, "call_abc")
        XCTAssertEqual(updated.status, .complete)
        XCTAssertEqual(updated.resultSummary, "total 0")
    }

    func testFixturePlanUpdate() throws {
        let events = try mapFixture(named: "plan_update")
        XCTAssertEqual(events.count, 1)
        guard case .plan(let snapshot) = events[0] else {
            return XCTFail("expected plan")
        }
        XCTAssertEqual(snapshot.items.count, 2)
        XCTAssertEqual(snapshot.items[0].id, "0")
        XCTAssertEqual(snapshot.items[0].content, "Read files")
        XCTAssertEqual(snapshot.items[0].status, .completed)
        XCTAssertEqual(snapshot.items[1].status, .inProgress)
    }

    func testFixtureIgnoredAndNoise() throws {
        // user_message_chunk, available_commands, vendor, blanks, bad JSON, success result
        let events = try mapFixture(named: "ignored_and_noise")
        XCTAssertEqual(
            events,
            [
                .agentMessageChunk("only-mapped"),
                .failed("boom"),
            ]
        )
    }

    func testFixtureMixedTurnSequence() throws {
        let events = try mapFixture(named: "mixed_turn_sequence")
        // thought → tool_call → tool_call_update → plan → message
        XCTAssertEqual(events.count, 5)
        XCTAssertEqual(events[0], .agentThoughtChunk("planning"))
        guard case .toolCall = events[1] else { return XCTFail("toolCall") }
        guard case .toolCallUpdate = events[2] else { return XCTFail("toolCallUpdate") }
        guard case .plan = events[3] else { return XCTFail("plan") }
        XCTAssertEqual(events[4], .agentMessageChunk("done"))
    }

    // MARK: - Helpers

    /// Build a full JSON-RPC `session/update` NDJSON line.
    /// `updateFields` is a JSON object body fragment (comma-separated fields after sessionUpdate).
    private func sessionUpdateLine(
        sessionUpdate: String,
        updateFields: String,
        sessionId: String = "sess-1"
    ) -> String {
        let fields = updateFields.trimmingCharacters(in: .whitespacesAndNewlines)
        let updateBody: String
        if fields.isEmpty {
            updateBody = #"{"sessionUpdate":"\#(sessionUpdate)"}"#
        } else {
            // Ensure leading comma if fragment doesn't start with one.
            let suffix = fields.hasPrefix(",") ? fields : "," + fields
            updateBody = #"{"sessionUpdate":"\#(sessionUpdate)"\#(suffix)}"#
        }
        return #"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"\#(sessionId)","update":\#(updateBody)}}"#
    }

    private func mapFixture(named name: String) throws -> [StreamEvent] {
        let url = fixtureURL(named: name)
        let contents = try String(contentsOf: url, encoding: .utf8)
        return contents
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { ACPEventMapper.mapLine(String($0)) }
    }

    private func fixtureURL(named name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("acp")
            .appendingPathComponent("\(name).ndjson")
    }
}

import XCTest
import GrokBridge
import GrokDomain

/// Phase 3 tests: fixture NDJSON → `StreamEvent` via pure `StreamingJSONEventMapper`.
///
/// Live `grok 0.2.93` `--output-format streaming-json` emits NDJSON lines shaped like:
/// ```
/// {"type":"thought","data":"The"}
/// {"type":"text","data":"hi"}
/// {"type":"end","stopReason":"EndTurn","sessionId":"…","requestId":"…"}
/// ```
/// Observed types in headless mode: `thought`, `text`, `end` only. Tool activity
/// may not appear as separate line types — mapper must ignore unknown `type`s
/// without failing (forward-compatible).
///
/// Public surface under test (contract for implementers):
///
/// ```
/// // Packages/GrokBridge/Sources/GrokBridge/Fallback/StreamingJSONEventMapper.swift
///
/// public enum StreamingJSONEventMapper {
///     /// Map one stdout NDJSON line to a domain event.
///     /// - Returns `nil` for blank/whitespace lines, non-JSON, missing `type`,
///       unknown `type`, or known types without a usable string `data` payload
///       (except `end`, which has no `data`).
///     /// - Does **not** emit `.turnStarted` (SessionRuntime / client does that
///       at send time). Does **not** throw — never fail the stream on one bad line.
///     public static func mapLine(_ line: String) -> StreamEvent?
/// }
/// ```
///
/// Mapping table (v1, grok 0.2.93):
/// | JSON `type` | → `StreamEvent` |
/// |-------------|--------------------------------|
/// | `"text"`    | `.agentMessageChunk(data)`     |
/// | `"thought"` | `.agentThoughtChunk(data)`     |
/// | `"end"`     | `.turnComplete`                |
/// | other       | ignore (`nil`)                 |
///
/// Notes:
/// - Trim surrounding whitespace on the line before parse.
/// - `data` must be a JSON string for `text` / `thought`; missing/non-string → `nil`.
/// - Empty-string `data` still maps (preserve fidelity); only missing/wrong type skips.
/// - `end` extra fields (`stopReason`, `sessionId`, `requestId`) are ignored for now;
///   always emit `.turnComplete` (domain has no associated stop reason).
/// - `turnStarted` is **not** produced by the mapper.
final class StreamingJSONEventMapperTests: XCTestCase {

    // MARK: - mapLine: known types

    func testMapLineTextChunk() {
        let event = StreamingJSONEventMapper.mapLine(#"{"type":"text","data":"hi"}"#)
        XCTAssertEqual(event, StreamEvent.agentMessageChunk("hi"))
    }

    func testMapLineThoughtChunk() {
        let event = StreamingJSONEventMapper.mapLine(#"{"type":"thought","data":"The"}"#)
        XCTAssertEqual(event, StreamEvent.agentThoughtChunk("The"))
    }

    func testMapLineThoughtChunkWithLeadingSpaceInData() {
        // Live grok often streams word pieces with a leading space.
        let event = StreamingJSONEventMapper.mapLine(#"{"type":"thought","data":" user"}"#)
        XCTAssertEqual(event, StreamEvent.agentThoughtChunk(" user"))
    }

    func testMapLineEndBecomesTurnComplete() {
        let line =
            #"{"type":"end","stopReason":"EndTurn","sessionId":"sess-1","requestId":"req-1"}"#
        let event = StreamingJSONEventMapper.mapLine(line)
        XCTAssertEqual(event, StreamEvent.turnComplete)
    }

    func testMapLineEndIgnoresStopReasonVariants() {
        let maxTokens =
            #"{"type":"end","stopReason":"MaxTokens","sessionId":"s","requestId":"r"}"#
        XCTAssertEqual(StreamingJSONEventMapper.mapLine(maxTokens), StreamEvent.turnComplete)

        let minimal = #"{"type":"end"}"#
        XCTAssertEqual(StreamingJSONEventMapper.mapLine(minimal), StreamEvent.turnComplete)
    }

    func testMapLineEmptyStringDataStillEmitsChunk() {
        XCTAssertEqual(
            StreamingJSONEventMapper.mapLine(#"{"type":"text","data":""}"#),
            StreamEvent.agentMessageChunk("")
        )
        XCTAssertEqual(
            StreamingJSONEventMapper.mapLine(#"{"type":"thought","data":""}"#),
            StreamEvent.agentThoughtChunk("")
        )
    }

    // MARK: - mapLine: ignore / nil paths

    func testMapLineUnknownTypeReturnsNil() {
        XCTAssertNil(
            StreamingJSONEventMapper.mapLine(#"{"type":"tool_call","id":"tc1","name":"bash"}"#)
        )
        XCTAssertNil(
            StreamingJSONEventMapper.mapLine(#"{"type":"status","data":"running"}"#)
        )
        XCTAssertNil(
            StreamingJSONEventMapper.mapLine(#"{"type":"custom_future","payload":true}"#)
        )
    }

    func testMapLineBlankAndWhitespaceReturnsNil() {
        XCTAssertNil(StreamingJSONEventMapper.mapLine(""))
        XCTAssertNil(StreamingJSONEventMapper.mapLine("   "))
        XCTAssertNil(StreamingJSONEventMapper.mapLine("\t\n"))
    }

    func testMapLineInvalidJSONReturnsNil() {
        XCTAssertNil(StreamingJSONEventMapper.mapLine("not-json"))
        XCTAssertNil(StreamingJSONEventMapper.mapLine("{"))
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"type":"text","data":"unterminated"#))
    }

    func testMapLineMissingTypeReturnsNil() {
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"foo":"bar"}"#))
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"data":"hi"}"#))
    }

    func testMapLineTextOrThoughtWithoutStringDataReturnsNil() {
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"type":"text"}"#))
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"type":"thought"}"#))
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"type":"text","data":null}"#))
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"type":"text","data":42}"#))
        XCTAssertNil(StreamingJSONEventMapper.mapLine(#"{"type":"thought","data":{"x":1}}"#))
    }

    func testMapLineTrimsSurroundingWhitespace() {
        let padded = "  {\"type\":\"text\",\"data\":\"x\"}  \n"
        XCTAssertEqual(
            StreamingJSONEventMapper.mapLine(padded),
            StreamEvent.agentMessageChunk("x")
        )
    }

    func testMapLineDoesNotEmitTurnStarted() {
        // turnStarted is client-side at prompt send; mapper only maps wire lines.
        let lines = [
            #"{"type":"text","data":"hi"}"#,
            #"{"type":"end","stopReason":"EndTurn"}"#,
        ]
        let events: [StreamEvent] = lines.compactMap { StreamingJSONEventMapper.mapLine($0) }
        XCTAssertFalse(events.contains(StreamEvent.turnStarted))
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentMessageChunk("hi"),
                StreamEvent.turnComplete,
            ]
        )
    }

    // MARK: - Multi-chunk sequences (inline)

    func testMultiChunkTextThenEnd() {
        let lines = [
            #"{"type":"text","data":"Hel"}"#,
            #"{"type":"text","data":"lo"}"#,
            #"{"type":"text","data":"!"}"#,
            #"{"type":"end","stopReason":"EndTurn","sessionId":"s","requestId":"r"}"#,
        ]
        let events: [StreamEvent] = lines.compactMap { StreamingJSONEventMapper.mapLine($0) }
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentMessageChunk("Hel"),
                StreamEvent.agentMessageChunk("lo"),
                StreamEvent.agentMessageChunk("!"),
                StreamEvent.turnComplete,
            ]
        )
    }

    func testMultiChunkThoughtThenTextThenEnd() {
        let lines = [
            #"{"type":"thought","data":"The"}"#,
            #"{"type":"thought","data":" user"}"#,
            #"{"type":"text","data":"hi"}"#,
            #"{"type":"end","stopReason":"EndTurn"}"#,
        ]
        let events: [StreamEvent] = lines.compactMap { StreamingJSONEventMapper.mapLine($0) }
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentThoughtChunk("The"),
                StreamEvent.agentThoughtChunk(" user"),
                StreamEvent.agentMessageChunk("hi"),
                StreamEvent.turnComplete,
            ]
        )
    }

    func testUnknownTypesInterleavedDoNotBreakSequence() {
        let lines = [
            #"{"type":"thought","data":"plan"}"#,
            #"{"type":"tool_call","id":"tc1"}"#,
            #"{"type":"text","data":"ok"}"#,
            #"{"type":"status","data":"running"}"#,
            #"{"type":"end","stopReason":"EndTurn"}"#,
            #"{"type":"custom_future","payload":true}"#,
        ]
        let events: [StreamEvent] = lines.compactMap { StreamingJSONEventMapper.mapLine($0) }
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentThoughtChunk("plan"),
                StreamEvent.agentMessageChunk("ok"),
                StreamEvent.turnComplete,
            ]
        )
    }

    // MARK: - Fixture files (Fixtures/*.ndjson)

    func testFixtureTextEnd() throws {
        let events = try mapFixture(named: "text_end")
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentMessageChunk("hi"),
                StreamEvent.turnComplete,
            ]
        )
    }

    func testFixtureMultiChunkThoughtText() throws {
        let events = try mapFixture(named: "multi_chunk_thought_text")
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentThoughtChunk("The"),
                StreamEvent.agentThoughtChunk(" user"),
                StreamEvent.agentThoughtChunk(" greets"),
                StreamEvent.agentMessageChunk("Hel"),
                StreamEvent.agentMessageChunk("lo"),
                StreamEvent.agentMessageChunk("!"),
                StreamEvent.turnComplete,
            ]
        )
    }

    func testFixtureUnknownTypesMixed() throws {
        let events = try mapFixture(named: "unknown_types_mixed")
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentThoughtChunk("plan"),
                StreamEvent.agentMessageChunk("ok"),
                StreamEvent.turnComplete,
            ]
        )
    }

    func testFixtureNoiseAndEdge() throws {
        // blank lines, invalid JSON, missing data, unknown shape — all skipped
        let events = try mapFixture(named: "noise_and_edge")
        XCTAssertEqual(
            events,
            [
                StreamEvent.agentMessageChunk("a"),
                StreamEvent.agentThoughtChunk("b"),
                StreamEvent.turnComplete,
            ]
        )
    }

    func testFixtureLiveSampleHiFromGrok0293() throws {
        // Captured from: grok 0.2.93 `grok -p "say hi in one word" --output-format streaming-json`
        let events = try mapFixture(named: "live_sample_hi")

        XCTAssertFalse(events.isEmpty)
        XCTAssertEqual(events.last, StreamEvent.turnComplete)

        let thoughts = events.compactMap { event -> String? in
            if case .agentThoughtChunk(let s) = event { return s }
            return nil
        }
        let texts = events.compactMap { event -> String? in
            if case .agentMessageChunk(let s) = event { return s }
            return nil
        }

        XCTAssertFalse(thoughts.isEmpty, "live sample includes thought chunks")
        XCTAssertEqual(texts, ["Hi"])
        XCTAssertEqual(thoughts.first, "The")
        // Full thought stream concatenates to a readable reasoning trace.
        let thoughtJoined = thoughts.joined()
        XCTAssertTrue(
            thoughtJoined.contains("user") || thoughtJoined.contains("greeting")
                || thoughtJoined.contains("hi"),
            "unexpected thought stream: \(thoughtJoined)"
        )

        // Only known mapped cases appear.
        for event in events {
            switch event {
            case .agentThoughtChunk, .agentMessageChunk, .turnComplete:
                break
            default:
                XCTFail("live sample must not map to \(event)")
            }
        }
    }

    func testFixtureLiveSampleEventCounts() throws {
        let events = try mapFixture(named: "live_sample_hi")
        let thoughtCount = events.filter {
            if case .agentThoughtChunk = $0 { return true }
            return false
        }.count
        let textCount = events.filter {
            if case .agentMessageChunk = $0 { return true }
            return false
        }.count
        let completeCount = events.filter { $0 == StreamEvent.turnComplete }.count

        XCTAssertEqual(thoughtCount, 17)
        XCTAssertEqual(textCount, 1)
        XCTAssertEqual(completeCount, 1)
        XCTAssertEqual(events.count, 19)
    }

    // MARK: - Helpers

    /// Load `Fixtures/<name>.ndjson` relative to this source file and map each line.
    private func mapFixture(named name: String) throws -> [StreamEvent] {
        let url = fixtureURL(named: name)
        let contents = try String(contentsOf: url, encoding: .utf8)
        return contents
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { StreamingJSONEventMapper.mapLine(String($0)) }
    }

    private func fixtureURL(named name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("\(name).ndjson")
    }
}

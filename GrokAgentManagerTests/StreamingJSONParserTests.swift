import XCTest
@testable import GrokAgentManager

/// Phase 3 contract: `StreamingJSONParser` converts line-delimited headless grok JSON into `StreamEvent` values.
final class StreamingJSONParserTests: XCTestCase {

    // MARK: - Single-line fixtures

    func testTextLineProducesMessageChunk() {
        var parser = StreamingJSONParser()

        let events = parser.feed("{\"type\":\"text\",\"data\":\"hello\"}\n")

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0], .messageChunk("hello"))
    }

    func testThoughtLineProducesThoughtChunk() {
        var parser = StreamingJSONParser()

        let events = parser.feed("{\"type\":\"thought\",\"data\":\"thinking...\"}\n")

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0], .thoughtChunk("thinking..."))
    }

    func testEndLineProducesTurnComplete() {
        var parser = StreamingJSONParser()

        let events = parser.feed("{\"type\":\"end\"}\n")

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0], .turnComplete(stopReason: nil))
    }

    // MARK: - Multi-line sequences

    func testMultipleLinesInSequenceProduceOrderedEvents() {
        var parser = StreamingJSONParser()
        let input = """
        {"type":"text","data":"hel"}
        {"type":"text","data":"lo"}
        {"type":"thought","data":"hmm"}
        {"type":"end"}

        """

        let events = parser.feed(input)

        XCTAssertEqual(
            events,
            [
                .messageChunk("hel"),
                .messageChunk("lo"),
                .thoughtChunk("hmm"),
                .turnComplete(stopReason: nil),
            ]
        )
    }

    func testFeedingLinesOneAtATimeAccumulatesEvents() {
        var parser = StreamingJSONParser()

        let first = parser.feed("{\"type\":\"text\",\"data\":\"one\"}\n")
        let second = parser.feed("{\"type\":\"text\",\"data\":\"two\"}\n")
        let third = parser.feed("{\"type\":\"end\"}\n")

        XCTAssertEqual(first, [.messageChunk("one")])
        XCTAssertEqual(second, [.messageChunk("two")])
        XCTAssertEqual(third, [.turnComplete(stopReason: nil)])
    }

    // MARK: - Edge cases

    func testEmptyLinesAreIgnored() {
        var parser = StreamingJSONParser()

        let events = parser.feed("\n\n   \n")

        XCTAssertTrue(events.isEmpty)
    }

    func testMalformedJSONLineProducesErrorEvent() {
        var parser = StreamingJSONParser()
        // Canonical shape: always `GrokIntegrationError.malformedJSON(line:)` with the raw offending line.
        let badLine = "{not valid json}"

        let events = parser.feed("\(badLine)\n")

        XCTAssertEqual(events.count, 1)
        guard case .error(let integrationError) = events[0] else {
            return XCTFail("Expected .error event for malformed JSON, got \(events)")
        }
        XCTAssertEqual(integrationError, .malformedJSON(line: badLine))
    }

    func testMalformedJSONUsesLineAssociatedValue() {
        var parser = StreamingJSONParser()
        let badLine = "bad"

        let events = parser.feed("\(badLine)\n")

        XCTAssertEqual(events, [.error(.malformedJSON(line: badLine))])
    }

    func testPartialLineBufferedAcrossFeedCalls() {
        var parser = StreamingJSONParser()

        let partial = parser.feed("{\"type\":\"text\",\"da")
        XCTAssertTrue(partial.isEmpty, "Incomplete line should buffer without emitting events")

        let completed = parser.feed("ta\":\"chunk\"}\n")

        XCTAssertEqual(completed, [.messageChunk("chunk")])
    }

    func testPartialLineAcrossMultipleFeedsEventuallyCompletes() {
        var parser = StreamingJSONParser()

        XCTAssertTrue(parser.feed("{\"typ").isEmpty)
        XCTAssertTrue(parser.feed("e\":\"text\",\"data\":").isEmpty)
        XCTAssertTrue(parser.feed("\"assembled\"}").isEmpty)

        let events = parser.feed("\n")

        XCTAssertEqual(events, [.messageChunk("assembled")])
    }

    func testTrailingPartialLineRemainsBufferedUntilNewline() {
        var parser = StreamingJSONParser()

        _ = parser.feed("{\"type\":\"text\",\"data\":\"first\"}\n")
        let trailing = parser.feed("{\"type\":\"text\",\"data\":\"second\"}")

        XCTAssertTrue(trailing.isEmpty)

        let completed = parser.feed("\n{\"type\":\"end\"}\n")

        XCTAssertEqual(
            completed,
            [
                .messageChunk("second"),
                .turnComplete(stopReason: nil),
            ]
        )
    }

    func testUnknownTypeLineIsSkippedWithoutError() {
        var parser = StreamingJSONParser()

        let events = parser.feed("{\"type\":\"future_event\",\"data\":\"ignored\"}\n")

        XCTAssertTrue(events.isEmpty)
    }

    func testTextLineWithMissingDataFieldProducesEmptyMessageChunk() {
        var parser = StreamingJSONParser()

        let events = parser.feed("{\"type\":\"text\"}\n")

        XCTAssertEqual(events, [.messageChunk("")])
    }
}
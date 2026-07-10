import XCTest
import GrokDomain

/// Phase 1 tests for `SessionStateMachine` transition rules.
///
/// Expected lifecycle (from data-model + chat-and-sessions):
/// create → `draft` → first prompt → `streaming` → `idle` → next prompt → `streaming` …
/// Failures → `error`; close → `archived` (terminal).
///
/// Public surface under test:
/// - `SessionStateMachine.canTransition(from:to:) -> Bool`
/// - `SessionStateMachine.transition(from:to:) throws -> SessionStatus`
final class SessionStateMachineTests: XCTestCase {

    // MARK: - Legal transitions

    func testDraftCanTransitionToStreaming() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .draft, to: .streaming))
        XCTAssertNoThrow(try SessionStateMachine.transition(from: .draft, to: .streaming))
    }

    func testDraftCanTransitionToActive() {
        // Process may become ready before the first prompt.
        XCTAssertTrue(SessionStateMachine.canTransition(from: .draft, to: .active))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .draft, to: .active),
            .active
        )
    }

    func testDraftCanTransitionToArchived() {
        // User discards an unused draft session.
        XCTAssertTrue(SessionStateMachine.canTransition(from: .draft, to: .archived))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .draft, to: .archived),
            .archived
        )
    }

    func testActiveCanTransitionToStreaming() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .active, to: .streaming))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .active, to: .streaming),
            .streaming
        )
    }

    func testActiveCanTransitionToError() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .active, to: .error))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .active, to: .error),
            .error
        )
    }

    func testActiveCanTransitionToArchived() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .active, to: .archived))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .active, to: .archived),
            .archived
        )
    }

    func testActiveCanTransitionToIdle() {
        // Process ready with no in-flight turn (e.g. resume without sending yet).
        XCTAssertTrue(SessionStateMachine.canTransition(from: .active, to: .idle))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .active, to: .idle),
            .idle
        )
    }

    func testStreamingTransitionsToIdleOnTurnComplete() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .streaming, to: .idle))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .streaming, to: .idle),
            .idle
        )
    }

    func testStreamingTransitionsToErrorOnFailure() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .streaming, to: .error))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .streaming, to: .error),
            .error
        )
    }

    func testIdleCanTransitionToStreamingOnNextPrompt() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .idle, to: .streaming))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .idle, to: .streaming),
            .streaming
        )
    }

    func testIdleCanTransitionToError() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .idle, to: .error))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .idle, to: .error),
            .error
        )
    }

    func testIdleCanTransitionToArchived() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .idle, to: .archived))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .idle, to: .archived),
            .archived
        )
    }

    func testIdleCanTransitionToActive() {
        // Runtime re-attached without starting a turn.
        XCTAssertTrue(SessionStateMachine.canTransition(from: .idle, to: .active))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .idle, to: .active),
            .active
        )
    }

    func testErrorCanTransitionToStreamingOnRestart() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .error, to: .streaming))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .error, to: .streaming),
            .streaming
        )
    }

    func testErrorCanTransitionToIdleOnRestart() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .error, to: .idle))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .error, to: .idle),
            .idle
        )
    }

    func testErrorCanTransitionToActiveOnRestart() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .error, to: .active))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .error, to: .active),
            .active
        )
    }

    func testErrorCanTransitionToArchived() {
        XCTAssertTrue(SessionStateMachine.canTransition(from: .error, to: .archived))
        XCTAssertEqual(
            try SessionStateMachine.transition(from: .error, to: .archived),
            .archived
        )
    }

    // MARK: - Illegal transitions

    func testArchivedRejectsAllOutboundTransitions() {
        let destinations: [SessionStatus] = [
            .draft, .active, .streaming, .idle, .error, .archived,
        ]
        for destination in destinations {
            XCTAssertFalse(
                SessionStateMachine.canTransition(from: .archived, to: destination),
                "archived must not transition to \(destination)"
            )
            XCTAssertThrowsError(
                try SessionStateMachine.transition(from: .archived, to: destination),
                "archived → \(destination) must throw"
            ) { error in
                assertInvalidTransition(error, from: .archived, to: destination)
            }
        }
    }

    func testArchivedCannotStartStreaming() {
        XCTAssertFalse(SessionStateMachine.canTransition(from: .archived, to: .streaming))
        XCTAssertThrowsError(
            try SessionStateMachine.transition(from: .archived, to: .streaming)
        )
    }

    func testDraftCannotSkipToIdle() {
        // First prompt must enter streaming (or active) before idle.
        XCTAssertFalse(SessionStateMachine.canTransition(from: .draft, to: .idle))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .draft, to: .idle))
    }

    func testDraftCannotTransitionToError() {
        // Failures occur after a process is involved (active/streaming/idle).
        XCTAssertFalse(SessionStateMachine.canTransition(from: .draft, to: .error))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .draft, to: .error))
    }

    func testStreamingCannotReturnToDraft() {
        XCTAssertFalse(SessionStateMachine.canTransition(from: .streaming, to: .draft))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .streaming, to: .draft))
    }

    func testStreamingCannotReturnToActive() {
        // Turn end goes to idle (or error), not back to active mid-turn semantics.
        XCTAssertFalse(SessionStateMachine.canTransition(from: .streaming, to: .active))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .streaming, to: .active))
    }

    func testStreamingCannotArchiveDirectly() {
        // Close after turn completes (idle) or after failure (error).
        XCTAssertFalse(SessionStateMachine.canTransition(from: .streaming, to: .archived))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .streaming, to: .archived))
    }

    func testIdleCannotReturnToDraft() {
        XCTAssertFalse(SessionStateMachine.canTransition(from: .idle, to: .draft))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .idle, to: .draft))
    }

    func testActiveCannotReturnToDraft() {
        XCTAssertFalse(SessionStateMachine.canTransition(from: .active, to: .draft))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .active, to: .draft))
    }

    func testErrorCannotReturnToDraft() {
        XCTAssertFalse(SessionStateMachine.canTransition(from: .error, to: .draft))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .error, to: .draft))
    }

    func testErrorCannotTransitionToArchivedViaStreamingWithoutRestart() {
        // Sanity: streaming is not a destination *from* error without choosing restart target.
        // (error → streaming is allowed as restart-with-prompt; this asserts self-loop rejection.)
        XCTAssertFalse(SessionStateMachine.canTransition(from: .error, to: .error))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: .error, to: .error))
    }

    func testSelfTransitionsAreRejected() {
        let statuses: [SessionStatus] = [
            .draft, .active, .streaming, .idle, .error, .archived,
        ]
        for status in statuses {
            XCTAssertFalse(
                SessionStateMachine.canTransition(from: status, to: status),
                "self-transition for \(status) must be rejected"
            )
            XCTAssertThrowsError(
                try SessionStateMachine.transition(from: status, to: status)
            )
        }
    }

    // MARK: - Happy-path sequences

    func testHappyPathDraftStreamingIdleStreaming() throws {
        var status = SessionStatus.draft
        status = try SessionStateMachine.transition(from: status, to: .streaming)
        XCTAssertEqual(status, .streaming)
        status = try SessionStateMachine.transition(from: status, to: .idle)
        XCTAssertEqual(status, .idle)
        status = try SessionStateMachine.transition(from: status, to: .streaming)
        XCTAssertEqual(status, .streaming)
        status = try SessionStateMachine.transition(from: status, to: .idle)
        XCTAssertEqual(status, .idle)
    }

    func testHappyPathDraftActiveStreamingIdle() throws {
        var status = SessionStatus.draft
        status = try SessionStateMachine.transition(from: status, to: .active)
        status = try SessionStateMachine.transition(from: status, to: .streaming)
        status = try SessionStateMachine.transition(from: status, to: .idle)
        XCTAssertEqual(status, .idle)
    }

    func testRecoveryPathStreamingErrorIdle() throws {
        var status = SessionStatus.streaming
        status = try SessionStateMachine.transition(from: status, to: .error)
        status = try SessionStateMachine.transition(from: status, to: .idle)
        XCTAssertEqual(status, .idle)
    }

    func testArchivePathIdleToArchivedIsTerminal() throws {
        var status = SessionStatus.idle
        status = try SessionStateMachine.transition(from: status, to: .archived)
        XCTAssertEqual(status, .archived)
        XCTAssertFalse(SessionStateMachine.canTransition(from: status, to: .streaming))
        XCTAssertThrowsError(try SessionStateMachine.transition(from: status, to: .streaming))
    }

    // MARK: - canTransition / transition consistency

    func testCanTransitionMatchesThrowingTransitionForAllPairs() {
        let statuses: [SessionStatus] = [
            .draft, .active, .streaming, .idle, .error, .archived,
        ]
        for from in statuses {
            for to in statuses {
                let allowed = SessionStateMachine.canTransition(from: from, to: to)
                if allowed {
                    XCTAssertNoThrow(
                        try SessionStateMachine.transition(from: from, to: to),
                        "canTransition true but transition threw for \(from) → \(to)"
                    )
                } else {
                    XCTAssertThrowsError(
                        try SessionStateMachine.transition(from: from, to: to),
                        "canTransition false but transition succeeded for \(from) → \(to)"
                    )
                }
            }
        }
    }

    // MARK: - Helpers

    private func assertInvalidTransition(
        _ error: Error,
        from: SessionStatus,
        to: SessionStatus,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let domainError = error as? DomainError else {
            XCTFail(
                "Expected DomainError, got \(type(of: error)): \(error)",
                file: file,
                line: line
            )
            return
        }
        switch domainError {
        case let .invalidTransition(from: reportedFrom, to: reportedTo):
            XCTAssertEqual(reportedFrom, from, file: file, line: line)
            XCTAssertEqual(reportedTo, to, file: file, line: line)
        default:
            XCTFail(
                "Expected DomainError.invalidTransition, got \(domainError)",
                file: file,
                line: line
            )
        }
    }
}

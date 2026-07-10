import XCTest
import GrokDomain

/// Phase 1 tests for domain validators.
///
/// Public surface under test:
/// - `AgentNameValidator.validate(_:)` throws `DomainError` on invalid names
/// - `SessionTitleValidator.validate(_:)` throws `DomainError` on invalid titles
///
/// Rules (data-model + agent-management requirements):
/// - Agent name: non-empty, no `/`, no leading `.`
/// - Session title (rename): non-empty after trim
final class ValidatorTests: XCTestCase {

    // MARK: - AgentNameValidator — valid

    func testAgentNameAcceptsSimpleName() {
        XCTAssertNoThrow(try AgentNameValidator.validate("my-agent"))
    }

    func testAgentNameAcceptsAlphanumeric() {
        XCTAssertNoThrow(try AgentNameValidator.validate("codeReview42"))
    }

    func testAgentNameAcceptsUnderscores() {
        XCTAssertNoThrow(try AgentNameValidator.validate("my_agent"))
    }

    func testAgentNameAcceptsDotsThatAreNotLeading() {
        XCTAssertNoThrow(try AgentNameValidator.validate("foo.bar"))
    }

    func testAgentNameAcceptsSingleCharacter() {
        XCTAssertNoThrow(try AgentNameValidator.validate("a"))
    }

    // MARK: - AgentNameValidator — invalid

    func testAgentNameRejectsEmpty() {
        XCTAssertThrowsError(try AgentNameValidator.validate("")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsWhitespaceOnly() {
        XCTAssertThrowsError(try AgentNameValidator.validate("   ")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsPathSeparator() {
        XCTAssertThrowsError(try AgentNameValidator.validate("path/to/agent")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsTrailingPathComponentStyle() {
        XCTAssertThrowsError(try AgentNameValidator.validate("agents/my-agent")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsLeadingSlash() {
        XCTAssertThrowsError(try AgentNameValidator.validate("/root-agent")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsLeadingDot() {
        XCTAssertThrowsError(try AgentNameValidator.validate(".hidden")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsPaddedLeadingDot() {
        // Leading-dot rule applies after trim (phase-1 SHOULD-FIX).
        XCTAssertThrowsError(try AgentNameValidator.validate("  .hidden")) { error in
            assertValidationError(error)
        }
        XCTAssertThrowsError(try AgentNameValidator.validate("\t.hidden\n")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsDotOnly() {
        XCTAssertThrowsError(try AgentNameValidator.validate(".")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsDotSlash() {
        XCTAssertThrowsError(try AgentNameValidator.validate("./sneaky")) { error in
            assertValidationError(error)
        }
    }

    func testAgentNameRejectsNameContainingSlashInMiddle() {
        XCTAssertThrowsError(try AgentNameValidator.validate("a/b")) { error in
            assertValidationError(error)
        }
    }

    // MARK: - SessionTitleValidator — valid

    func testSessionTitleAcceptsNormalTitle() {
        XCTAssertNoThrow(try SessionTitleValidator.validate("Fix auth flow"))
    }

    func testSessionTitleAcceptsDefaultNewSession() {
        XCTAssertNoThrow(try SessionTitleValidator.validate("New Session"))
    }

    func testSessionTitleAcceptsSingleNonWhitespaceCharacter() {
        XCTAssertNoThrow(try SessionTitleValidator.validate("x"))
    }

    func testSessionTitleAcceptsTitleWithInternalSpaces() {
        XCTAssertNoThrow(try SessionTitleValidator.validate("hello world"))
    }

    // MARK: - SessionTitleValidator — invalid

    func testSessionTitleRejectsEmpty() {
        XCTAssertThrowsError(try SessionTitleValidator.validate("")) { error in
            assertValidationError(error)
        }
    }

    func testSessionTitleRejectsWhitespaceOnly() {
        XCTAssertThrowsError(try SessionTitleValidator.validate("   ")) { error in
            assertValidationError(error)
        }
    }

    func testSessionTitleRejectsTabsAndNewlinesOnly() {
        XCTAssertThrowsError(try SessionTitleValidator.validate("\t\n")) { error in
            assertValidationError(error)
        }
    }

    func testSessionTitleAllowsLeadingAndTrailingWhitespaceIfCoreNonEmpty() {
        // Validation is "non-empty after trim"; surrounding whitespace is OK at the validator layer
        // (storage/UI may still trim when persisting).
        XCTAssertNoThrow(try SessionTitleValidator.validate("  Fix auth  "))
    }

    // MARK: - Helpers

    private func assertValidationError(
        _ error: Error,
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
        // Validators must not surface transition errors.
        if case .invalidTransition(from: _, to: _) = domainError {
            XCTFail(
                "Unexpected invalidTransition for validator: \(domainError)",
                file: file,
                line: line
            )
        }
    }
}

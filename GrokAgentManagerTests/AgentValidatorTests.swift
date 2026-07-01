import XCTest
@testable import GrokAgentManager

/// Phase 7 contract: `AgentValidator` enforces filesystem-safe names and uniqueness rules.
final class AgentValidatorTests: XCTestCase {
    private let validator = AgentValidator()

    private func makeDocument(name: String) -> AgentFileDocument {
        AgentFileDocument(
            name: name,
            description: "Test",
            model: "grok-build",
            tools: nil,
            disallowedTools: nil,
            rawFrontmatter: [:],
            promptBody: "Prompt"
        )
    }

    func testValidNamePassesValidation() {
        let result = validator.validate(
            makeDocument(name: "my-agent_2"),
            mode: .create,
            existingUserAgentNames: []
        )

        XCTAssertTrue(result.isValid)
        XCTAssertTrue(result.errors.isEmpty)
    }

    func testEmptyNameFailsValidation() {
        let result = validator.validate(
            makeDocument(name: "   "),
            mode: .create,
            existingUserAgentNames: []
        )

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errors.contains("Name is required."))
    }

    func testInvalidCharactersFailValidation() {
        let result = validator.validate(
            makeDocument(name: "bad/name"),
            mode: .create,
            existingUserAgentNames: []
        )

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errors.contains { $0.contains("slashes") })
    }

    func testLeadingDotFailsValidation() {
        let result = validator.validate(
            makeDocument(name: ".hidden"),
            mode: .create,
            existingUserAgentNames: []
        )

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errors.contains { $0.contains("dot") })
    }

    func testCreateRejectsDuplicateName() {
        let result = validator.validate(
            makeDocument(name: "existing"),
            mode: .create,
            existingUserAgentNames: ["existing"]
        )

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errors.contains { $0.contains("already exists") })
    }

    func testUpdateAllowsSameName() {
        let result = validator.validate(
            makeDocument(name: "existing"),
            mode: .update,
            existingUserAgentNames: ["existing"],
            originalName: "existing"
        )

        XCTAssertTrue(result.isValid)
    }

    func testUpdateRejectsRenameCollision() {
        let result = validator.validate(
            makeDocument(name: "taken"),
            mode: .update,
            existingUserAgentNames: ["taken", "original"],
            originalName: "original"
        )

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errors.contains { $0.contains("already exists") })
    }

    func testSuggestDuplicateNameAppendsCopySuffix() {
        let first = validator.suggestDuplicateName(from: "reviewer", existingUserAgentNames: [])
        XCTAssertEqual(first, "reviewer-copy")
    }

    func testSuggestDuplicateNameIncrementsNumericSuffix() {
        let suggested = validator.suggestDuplicateName(
            from: "reviewer",
            existingUserAgentNames: ["reviewer-copy", "reviewer-copy-2"]
        )

        XCTAssertEqual(suggested, "reviewer-copy-3")
    }
}
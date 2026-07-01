import XCTest
@testable import GrokAgentManager

/// Phase 7 contract: `AgentFileParser` parses and serializes ~/.grok/agents/*.md frontmatter files.
final class AgentFileParserTests: XCTestCase {

    func testParseStandardAgentFile() throws {
        let content = """
---
name: my-agent
description: Helps with SwiftUI reviews
model: grok-build
tools: Read,Grep
disallowedTools: Shell
---

You are a senior macOS engineer specializing in SwiftUI.
"""

        let document = try AgentFileParser.parse(content)

        XCTAssertEqual(document.name, "my-agent")
        XCTAssertEqual(document.description, "Helps with SwiftUI reviews")
        XCTAssertEqual(document.model, "grok-build")
        XCTAssertEqual(document.tools, "Read,Grep")
        XCTAssertEqual(document.disallowedTools, "Shell")
        XCTAssertEqual(document.promptBody, "You are a senior macOS engineer specializing in SwiftUI.\n")
        XCTAssertTrue(document.rawFrontmatter.isEmpty)
    }

    func testParsePreservesUnknownFrontmatterKeys() throws {
        let content = """
---
name: extra-keys
customFlag: enabled
---

Prompt body.
"""

        let document = try AgentFileParser.parse(content)

        XCTAssertEqual(document.name, "extra-keys")
        XCTAssertEqual(document.rawFrontmatter["customFlag"], "enabled")
    }

    func testParseMissingFrontmatterThrows() {
        XCTAssertThrowsError(try AgentFileParser.parse("No frontmatter here")) { error in
            XCTAssertEqual(error as? AgentFileParserError, .missingFrontmatter)
        }
    }

    func testParseMissingNameThrows() {
        let content = """
---
description: Missing name
---

Body
"""

        XCTAssertThrowsError(try AgentFileParser.parse(content)) { error in
            XCTAssertEqual(error as? AgentFileParserError, .missingName)
        }
    }

    func testSerializeRoundTrip() throws {
        let original = AgentFileDocument(
            name: "round-trip",
            description: "Test agent",
            model: "grok-build",
            tools: "Read",
            disallowedTools: nil,
            rawFrontmatter: ["priority": "high"],
            promptBody: "Respond concisely.\n"
        )

        let serialized = try AgentFileParser.serialize(original)
        let parsed = try AgentFileParser.parse(serialized)

        XCTAssertEqual(parsed, original)
    }

    func testSerializeOmitsEmptyOptionalFields() throws {
        let document = AgentFileDocument(
            name: "minimal",
            description: nil,
            model: nil,
            tools: nil,
            disallowedTools: nil,
            rawFrontmatter: [:],
            promptBody: "Only a prompt.\n"
        )

        let serialized = try AgentFileParser.serialize(document)

        XCTAssertTrue(serialized.contains("name: minimal"))
        XCTAssertFalse(serialized.contains("description:"))
        XCTAssertFalse(serialized.contains("model:"))
        XCTAssertTrue(serialized.hasSuffix("Only a prompt.\n"))
    }
}
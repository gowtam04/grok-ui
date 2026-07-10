import XCTest
import Foundation
import GrokAgentFiles
import GrokDomain

/// Phase 6 package tests for `AgentMarkdownCodec` (YAML frontmatter + markdown body).
///
/// File format (`data-model.md`, `agent-management.md`):
/// ```markdown
/// ---
/// name: my-agent
/// description: ...
/// model: grok-build
/// ---
///
/// System prompt body...
/// ```
///
/// Public surface under test (contract for implementers):
///
/// ```
/// // Packages/GrokAgentFiles/Sources/GrokAgentFiles/AgentMarkdownCodec.swift
///
/// /// Structured view of an agent markdown file (frontmatter + body).
/// /// Does **not** include inventory-only fields (`source`, `filePath`,
/// /// `isEditable`, `parseError`) — those are filled by `AgentRepository`.
/// public struct AgentMarkdownDocument: Equatable, Sendable {
///     public var name: String
///     public var description: String?
///     public var model: String?
///     public var tools: String?
///     public var disallowedTools: String?
///     /// Unknown frontmatter keys preserved for round-trip (stringified values).
///     public var extraFrontmatter: [String: String]
///     public var promptBody: String
///
///     public init(
///         name: String,
///         description: String?,
///         model: String?,
///         tools: String?,
///         disallowedTools: String?,
///         extraFrontmatter: [String: String],
///         promptBody: String
///     )
/// }
///
/// public enum AgentMarkdownCodec {
///     /// Parse agent markdown into structured fields.
///     /// - Requires a YAML frontmatter block delimited by `---` lines.
///     /// - Body may be empty.
///     /// - Known keys: name, description, model, tools, disallowedTools
///       (also accept snake_case `disallowed_tools` if present — map to
///       `disallowedTools`).
///     /// - All other frontmatter keys → `extraFrontmatter` as strings.
///     /// - Throws `AgentFilesError` on missing frontmatter / invalid YAML /
///       missing `name`.
///     public static func decode(_ markdown: String) throws -> AgentMarkdownDocument
///
///     /// Serialize document to markdown with YAML frontmatter.
///     /// - Emits known keys when non-nil; emits every `extraFrontmatter` entry.
///     /// - Round-trip: `decode(encode(doc))` preserves name, known fields,
///       extras, and body (formatting of YAML may differ; semantic equality).
///     public static func encode(_ document: AgentMarkdownDocument) throws -> String
/// }
///
/// // Packages/GrokAgentFiles/Sources/GrokAgentFiles/Errors/AgentFilesError.swift
///
/// public enum AgentFilesError: Error, Equatable, Sendable {
///     case missingFrontmatter
///     case invalidYAML(String)
///     case missingName
///     case invalidName(String)   // optional: if codec integrates AgentNameValidator
///     case io(String)            // repository-level; codec need not emit
///     case duplicateName(String) // repository-level; codec need not emit
/// }
/// ```
///
/// Behavioral notes:
/// - Frontmatter block is required; body may be empty.
/// - Unknown keys must survive encode → decode (pass-through).
/// - Codec is pure string I/O (no filesystem); repository owns `~/.grok/agents/`.
/// - Optional: call `AgentNameValidator` on decode/encode — tests below mark
///   validation as soft/optional where noted.
final class AgentMarkdownCodecTests: XCTestCase {

    // MARK: - Parse frontmatter + body

    func testDecodeMinimalAgent() throws {
        let markdown = """
        ---
        name: minimal
        ---

        Hello body
        """
        let doc = try AgentMarkdownCodec.decode(markdown)
        XCTAssertEqual(doc.name, "minimal")
        XCTAssertNil(doc.description)
        XCTAssertNil(doc.model)
        XCTAssertNil(doc.tools)
        XCTAssertNil(doc.disallowedTools)
        XCTAssertTrue(doc.extraFrontmatter.isEmpty)
        XCTAssertEqual(doc.promptBody.trimmingCharacters(in: .whitespacesAndNewlines), "Hello body")
    }

    func testDecodeKnownFrontmatterFields() throws {
        let markdown = """
        ---
        name: code-review
        description: Reviews pull requests
        model: grok-build
        tools: read_file,grep
        disallowedTools: shell
        ---

        You review code carefully.
        """
        let doc = try AgentMarkdownCodec.decode(markdown)
        XCTAssertEqual(doc.name, "code-review")
        XCTAssertEqual(doc.description, "Reviews pull requests")
        XCTAssertEqual(doc.model, "grok-build")
        XCTAssertEqual(doc.tools, "read_file,grep")
        XCTAssertEqual(doc.disallowedTools, "shell")
        XCTAssertEqual(
            doc.promptBody.trimmingCharacters(in: .whitespacesAndNewlines),
            "You review code carefully."
        )
    }

    func testDecodeAllowsEmptyBody() throws {
        let markdown = """
        ---
        name: empty-body
        ---
        """
        let doc = try AgentMarkdownCodec.decode(markdown)
        XCTAssertEqual(doc.name, "empty-body")
        XCTAssertTrue(
            doc.promptBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "Body may be empty; frontmatter alone is valid"
        )
    }

    func testDecodePreservesMultilineBody() throws {
        let markdown = """
        ---
        name: multi
        ---

        Line one

        Line three
        """
        let doc = try AgentMarkdownCodec.decode(markdown)
        XCTAssertTrue(doc.promptBody.contains("Line one"))
        XCTAssertTrue(doc.promptBody.contains("Line three"))
    }

    func testDecodeCollectsUnknownKeysIntoExtraFrontmatter() throws {
        let markdown = """
        ---
        name: extras
        description: known
        priority: high
        customNote: keep-me
        tags: a,b,c
        ---

        Body
        """
        let doc = try AgentMarkdownCodec.decode(markdown)
        XCTAssertEqual(doc.name, "extras")
        XCTAssertEqual(doc.description, "known")
        // Known keys must not also appear in extras.
        XCTAssertNil(doc.extraFrontmatter["name"])
        XCTAssertNil(doc.extraFrontmatter["description"])
        XCTAssertEqual(doc.extraFrontmatter["priority"], "high")
        XCTAssertEqual(doc.extraFrontmatter["customNote"], "keep-me")
        XCTAssertEqual(doc.extraFrontmatter["tags"], "a,b,c")
    }

    // MARK: - sample-agent.md fixture

    func testDecodeSampleAgentFixture() throws {
        let markdown = try loadFixture(named: "sample-agent.md")
        let doc = try AgentMarkdownCodec.decode(markdown)

        XCTAssertEqual(doc.name, "sample-agent")
        XCTAssertEqual(doc.description, "Helps with SwiftUI code reviews")
        XCTAssertEqual(doc.model, "grok-build")
        XCTAssertEqual(doc.tools, "read_file,grep")
        XCTAssertEqual(doc.disallowedTools, "shell")
        XCTAssertEqual(doc.extraFrontmatter["priority"], "high")
        XCTAssertEqual(doc.extraFrontmatter["customNote"], "preserve-me-on-round-trip")
        XCTAssertTrue(doc.promptBody.contains("senior macOS engineer"))
        XCTAssertTrue(doc.promptBody.contains("accessibility"))
    }

    // MARK: - Round-trip preserves unknown keys

    func testRoundTripPreservesUnknownFrontmatterKeys() throws {
        let original = AgentMarkdownDocument(
            name: "round-trip",
            description: "desc",
            model: "grok-build",
            tools: "read_file",
            disallowedTools: nil,
            extraFrontmatter: [
                "priority": "high",
                "customNote": "preserve-me-on-round-trip",
                "vendor.x": "1",
            ],
            promptBody: "You are helpful.\n"
        )

        let encoded = try AgentMarkdownCodec.encode(original)
        let decoded = try AgentMarkdownCodec.decode(encoded)

        XCTAssertEqual(decoded.name, original.name)
        XCTAssertEqual(decoded.description, original.description)
        XCTAssertEqual(decoded.model, original.model)
        XCTAssertEqual(decoded.tools, original.tools)
        XCTAssertEqual(decoded.disallowedTools, original.disallowedTools)
        XCTAssertEqual(decoded.extraFrontmatter["priority"], "high")
        XCTAssertEqual(decoded.extraFrontmatter["customNote"], "preserve-me-on-round-trip")
        XCTAssertEqual(decoded.extraFrontmatter["vendor.x"], "1")
        XCTAssertEqual(
            decoded.promptBody.trimmingCharacters(in: .whitespacesAndNewlines),
            original.promptBody.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func testRoundTripSampleFixturePreservesExtrasAndBody() throws {
        let markdown = try loadFixture(named: "sample-agent.md")
        let first = try AgentMarkdownCodec.decode(markdown)
        let encoded = try AgentMarkdownCodec.encode(first)
        let second = try AgentMarkdownCodec.decode(encoded)

        XCTAssertEqual(second.name, first.name)
        XCTAssertEqual(second.description, first.description)
        XCTAssertEqual(second.model, first.model)
        XCTAssertEqual(second.tools, first.tools)
        XCTAssertEqual(second.disallowedTools, first.disallowedTools)
        XCTAssertEqual(second.extraFrontmatter, first.extraFrontmatter)
        XCTAssertEqual(
            second.promptBody.trimmingCharacters(in: .whitespacesAndNewlines),
            first.promptBody.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func testEncodeEmitsFrontmatterDelimitersAndName() throws {
        let doc = AgentMarkdownDocument(
            name: "emitter",
            description: "d",
            model: nil,
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: [:],
            promptBody: "Body text"
        )
        let encoded = try AgentMarkdownCodec.encode(doc)
        XCTAssertTrue(encoded.hasPrefix("---\n") || encoded.hasPrefix("---\r\n"),
                      "Encoded markdown must start with frontmatter fence")
        XCTAssertTrue(encoded.contains("name: emitter") || encoded.contains("name: \"emitter\""))
        // Closing fence before body
        let parts = encoded.components(separatedBy: "---")
        XCTAssertGreaterThanOrEqual(parts.count, 3, "Expected opening and closing --- fences")
        XCTAssertTrue(encoded.contains("Body text"))
    }

    func testEncodeOmitsNilKnownOptionalFields() throws {
        let doc = AgentMarkdownDocument(
            name: "sparse",
            description: nil,
            model: nil,
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: [:],
            promptBody: ""
        )
        let encoded = try AgentMarkdownCodec.encode(doc)
        // name is required; optional known keys should not appear as null noise.
        XCTAssertFalse(encoded.contains("description:"),
                       "Nil description should be omitted from YAML")
        XCTAssertFalse(encoded.contains("model:"),
                       "Nil model should be omitted from YAML")
    }

    // MARK: - Decode errors

    func testDecodeThrowsMissingFrontmatterWhenNoFence() throws {
        let markdown = "Just a prompt with no frontmatter\n"
        XCTAssertThrowsError(try AgentMarkdownCodec.decode(markdown)) { error in
            assertAgentFilesError(error, expected: .missingFrontmatter)
        }
    }

    func testDecodeThrowsMissingFrontmatterWhenOnlyBodyLikeText() throws {
        let markdown = """
        name: not-really-frontmatter
        description: no fences
        """
        XCTAssertThrowsError(try AgentMarkdownCodec.decode(markdown)) { error in
            assertAgentFilesError(error, expected: .missingFrontmatter)
        }
    }

    func testDecodeThrowsInvalidYAML() throws {
        // Unbalanced / invalid YAML inside fences.
        let markdown = """
        ---
        name: [unterminated
        ---

        Body
        """
        XCTAssertThrowsError(try AgentMarkdownCodec.decode(markdown)) { error in
            guard let filesError = error as? AgentFilesError else {
                XCTFail("Expected AgentFilesError, got \(error)")
                return
            }
            switch filesError {
            case .invalidYAML:
                break
            default:
                XCTFail("Expected .invalidYAML, got \(filesError)")
            }
        }
    }

    func testDecodeThrowsMissingName() throws {
        let markdown = """
        ---
        description: no name key
        model: grok-build
        ---

        Body
        """
        XCTAssertThrowsError(try AgentMarkdownCodec.decode(markdown)) { error in
            assertAgentFilesError(error, expected: .missingName)
        }
    }

    func testDecodeThrowsMissingNameWhenNameBlank() throws {
        let markdown = """
        ---
        name: ""
        ---

        Body
        """
        XCTAssertThrowsError(try AgentMarkdownCodec.decode(markdown)) { error in
            // blank name → missingName or invalidName both acceptable
            guard let filesError = error as? AgentFilesError else {
                XCTFail("Expected AgentFilesError, got \(error)")
                return
            }
            switch filesError {
            case .missingName, .invalidName:
                break
            default:
                XCTFail("Expected missingName or invalidName, got \(filesError)")
            }
        }
    }

    // MARK: - Agent name validation (optional integration)

    /// If the codec integrates `AgentNameValidator`, invalid names should fail decode.
    /// If not integrated, this test is skipped-style soft: only assert when
    /// `.invalidName` is the chosen error path.
    func testDecodeOptionalRejectsNameWithSlash() throws {
        let markdown = """
        ---
        name: bad/name
        ---

        Body
        """
        do {
            let doc = try AgentMarkdownCodec.decode(markdown)
            // Codec may defer validation to repository/editor — document that
            // name was parsed as-is.
            XCTAssertEqual(doc.name, "bad/name")
        } catch let error as AgentFilesError {
            switch error {
            case .invalidName(let name):
                XCTAssertTrue(name.contains("/"))
            default:
                XCTFail("If throwing, expected .invalidName, got \(error)")
            }
        }
    }

    func testDecodeOptionalRejectsLeadingDotName() throws {
        let markdown = """
        ---
        name: .hidden
        ---

        Body
        """
        do {
            let doc = try AgentMarkdownCodec.decode(markdown)
            XCTAssertEqual(doc.name, ".hidden")
        } catch let error as AgentFilesError {
            switch error {
            case .invalidName(let name):
                XCTAssertTrue(name.hasPrefix("."))
            default:
                XCTFail("If throwing, expected .invalidName, got \(error)")
            }
        }
    }

    func testEncodeOptionalRejectsInvalidName() throws {
        let doc = AgentMarkdownDocument(
            name: "bad/name",
            description: nil,
            model: nil,
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: [:],
            promptBody: "x"
        )
        do {
            _ = try AgentMarkdownCodec.encode(doc)
            // Allowed: codec is a pure serializer; repository validates names.
        } catch let error as AgentFilesError {
            switch error {
            case .invalidName:
                break
            default:
                XCTFail("If throwing, expected .invalidName, got \(error)")
            }
        }
    }

    // MARK: - Helpers

    private func loadFixture(named name: String) throws -> String {
        let url = fixtureURL(named: name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func fixtureURL(named name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
    }

    private func assertAgentFilesError(
        _ error: Error,
        expected: AgentFilesError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let filesError = error as? AgentFilesError else {
            XCTFail("Expected AgentFilesError, got \(error)", file: file, line: line)
            return
        }
        // Compare by case where associated values are unstable (e.g. invalidYAML detail).
        switch (filesError, expected) {
        case (.missingFrontmatter, .missingFrontmatter),
             (.missingName, .missingName):
            break
        case (.invalidYAML, .invalidYAML):
            break
        case (.invalidName(let a), .invalidName(let b)):
            XCTAssertEqual(a, b, file: file, line: line)
        case (.io, .io), (.duplicateName, .duplicateName):
            break
        default:
            XCTFail("Expected \(expected), got \(filesError)", file: file, line: line)
        }
    }
}

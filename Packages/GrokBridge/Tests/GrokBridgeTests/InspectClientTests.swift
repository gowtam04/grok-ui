import XCTest
import GrokBridge
import GrokDomain

/// Phase 6/8 tests for `GrokInspectSnapshot` parsing and `InspectClient` surface.
///
/// Fixture shape captured from live `grok inspect --json` (grok 0.2.93):
/// agents with `source.type` ∈ {builtin, user, project, plugin}; optional models;
/// optional auth section (not present on 0.2.93 — forward-compatible).
final class InspectClientTests: XCTestCase {

    // MARK: - Parse real-shape fixture

    func testParseSampleInspectAgentsAndSkills() throws {
        let data = try loadFixture(named: "sample_inspect")
        let snapshot = try GrokInspectSnapshot.parse(jsonData: data)

        XCTAssertEqual(snapshot.grokVersion, "0.2.93")
        XCTAssertEqual(snapshot.cwd, "/tmp/sample-project")
        XCTAssertEqual(snapshot.projectRoot, "/tmp/sample-project/")
        XCTAssertEqual(snapshot.projectTrusted, true)
        XCTAssertEqual(snapshot.loginPolicyAPIKeyAuthDisabled, false)

        XCTAssertEqual(snapshot.agents.count, 6)
        XCTAssertTrue(snapshot.models.isEmpty, "0.2.93 fixture has no models array")
        XCTAssertNil(snapshot.authHint, "0.2.93 fixture has no auth section")

        let byName = Dictionary(uniqueKeysWithValues: snapshot.agents.map { ($0.name, $0) })

        let general = try XCTUnwrap(byName["general-purpose"])
        XCTAssertEqual(general.sourceType, "builtin")
        XCTAssertEqual(general.domainSource, .builtIn)
        XCTAssertNil(general.filePath)
        XCTAssertTrue((general.description ?? "").contains("General-purpose"))

        let user = try XCTUnwrap(byName["my-code-reviewer"])
        XCTAssertEqual(user.sourceType, "user")
        XCTAssertEqual(user.domainSource, .user)
        XCTAssertEqual(user.filePath, "/Users/me/.grok/agents/my-code-reviewer.md")

        let project = try XCTUnwrap(byName["project-helper"])
        XCTAssertEqual(project.sourceType, "project")
        XCTAssertEqual(project.domainSource, .project)
        XCTAssertEqual(
            project.filePath,
            "/tmp/sample-project/.grok/agents/project-helper.md"
        )

        let plugin = try XCTUnwrap(byName["feature-dev:code-reviewer"])
        XCTAssertEqual(plugin.sourceType, "plugin")
        XCTAssertEqual(plugin.domainSource, .builtIn)
        XCTAssertEqual(plugin.pluginName, "feature-dev")
        XCTAssertNotNil(plugin.filePath)

        XCTAssertEqual(snapshot.skills.count, 2)
        XCTAssertEqual(snapshot.skills[0].name, "build-orchestrator")
        XCTAssertEqual(snapshot.skills[0].sourceType, "user")
        XCTAssertEqual(snapshot.skills[0].userInvocable, true)
    }

    func testParseSampleWithAuthAndModels() throws {
        let data = try loadFixture(named: "sample_inspect_with_auth_and_models")
        let snapshot = try GrokInspectSnapshot.parse(jsonData: data)

        XCTAssertEqual(snapshot.agents.count, 1)
        XCTAssertEqual(snapshot.models.count, 2)
        XCTAssertEqual(snapshot.models[0].id, "grok-4.5")
        XCTAssertEqual(snapshot.models[0].isDefault, true)
        XCTAssertEqual(snapshot.models[1].id, "grok-composer-2.5-fast")
        XCTAssertNil(snapshot.models[1].isDefault)

        let auth = try XCTUnwrap(snapshot.authHint)
        XCTAssertEqual(auth.isAuthenticated, true)
        XCTAssertEqual(auth.usernameOrHint, "user@example.com")
    }

    func testParseModelsAsStringArray() throws {
        let json = """
        {"agents":[],"models":["a","b","  "]}
        """
        let snapshot = try GrokInspectSnapshot.parse(jsonString: json)
        XCTAssertEqual(snapshot.models.map(\.id), ["a", "b"])
    }

    func testParseModelsObjectWithDefault() throws {
        let json = """
        {
          "agents": [],
          "models": {
            "default": "grok-4.5",
            "available": ["grok-4.5", "fast"]
          }
        }
        """
        let snapshot = try GrokInspectSnapshot.parse(jsonString: json)
        XCTAssertEqual(snapshot.models.count, 2)
        XCTAssertEqual(snapshot.models.first?.id, "grok-4.5")
        XCTAssertEqual(snapshot.models.first?.isDefault, true)
        XCTAssertEqual(snapshot.models[1].id, "fast")
    }

    func testParseSkipsAgentsWithoutName() throws {
        let json = """
        {
          "agents": [
            {"description": "no name", "source": {"type": "builtin"}},
            {"name": "ok", "source": {"type": "user", "path": "/x.md"}}
          ]
        }
        """
        let snapshot = try GrokInspectSnapshot.parse(jsonString: json)
        XCTAssertEqual(snapshot.agents.map(\.name), ["ok"])
        XCTAssertEqual(snapshot.agents[0].domainSource, .user)
    }

    func testParseEmptyStringThrows() {
        XCTAssertThrowsError(try GrokInspectSnapshot.parse(jsonString: "   ")) { error in
            guard let bridge = error as? BridgeError else {
                return XCTFail("Expected BridgeError, got \(error)")
            }
            if case .inspectFailed = bridge {
                // ok
            } else {
                XCTFail("Expected inspectFailed, got \(bridge)")
            }
        }
    }

    func testParseInvalidJSONThrows() {
        XCTAssertThrowsError(try GrokInspectSnapshot.parse(jsonString: "{not-json")) { error in
            guard let bridge = error as? BridgeError,
                  case .inspectFailed = bridge
            else {
                return XCTFail("Expected inspectFailed, got \(error)")
            }
        }
    }

    func testParseNonObjectRootThrows() {
        XCTAssertThrowsError(try GrokInspectSnapshot.parse(jsonString: "[1,2,3]")) { error in
            guard let bridge = error as? BridgeError,
                  case .inspectFailed(let detail) = bridge
            else {
                return XCTFail("Expected inspectFailed, got \(error)")
            }
            XCTAssertTrue(detail.contains("not a JSON object"))
        }
    }

    func testParseIgnoresUnknownTopLevelKeys() throws {
        let json = """
        {
          "agents": [{"name": "a", "source": {"type": "builtin"}}],
          "futureFeature": {"x": 1},
          "plugins": [{"name": "p"}]
        }
        """
        let snapshot = try GrokInspectSnapshot.parse(jsonString: json)
        XCTAssertEqual(snapshot.agents.count, 1)
        XCTAssertEqual(snapshot.agents[0].name, "a")
    }

    func testAuthHintFromUserSection() throws {
        let json = """
        {
          "agents": [],
          "user": { "email": "a@b.c" }
        }
        """
        let snapshot = try GrokInspectSnapshot.parse(jsonString: json)
        let auth = try XCTUnwrap(snapshot.authHint)
        XCTAssertEqual(auth.isAuthenticated, true)
        XCTAssertEqual(auth.usernameOrHint, "a@b.c")
    }

    func testAuthHintExplicitNotAuthenticated() throws {
        let json = """
        {
          "agents": [],
          "auth": { "authenticated": false, "message": "Please sign in" }
        }
        """
        let snapshot = try GrokInspectSnapshot.parse(jsonString: json)
        let auth = try XCTUnwrap(snapshot.authHint)
        XCTAssertEqual(auth.isAuthenticated, false)
        XCTAssertEqual(auth.detailMessage, "Please sign in")
    }

    // MARK: - InspectClient construction

    func testInspectClientProtocolSurface() {
        // Compile-time: InspectClient conforms and is constructible.
        let client: any InspectClientProtocol = InspectClient(
            grokPath: "/usr/local/bin/grok"
        )
        _ = client
    }

    // MARK: - Helpers

    private func loadFixture(named name: String) throws -> Data {
        let thisFile = URL(fileURLWithPath: #filePath)
        let url = thisFile
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("inspect")
            .appendingPathComponent("\(name).json")
        return try Data(contentsOf: url)
    }
}

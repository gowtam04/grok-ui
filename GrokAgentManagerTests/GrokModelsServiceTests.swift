import XCTest
@testable import GrokAgentManager

final class GrokModelsServiceTests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() {
        for directory in tempDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        tempDirectories.removeAll()
        super.tearDown()
    }

    func testParseModelsSplitsLinesAndTrimsWhitespace() {
        let stdout = """
        grok-build

        grok-code
        """

        XCTAssertEqual(
            GrokModelsService.parseModels(from: stdout),
            ["grok-build", "grok-code"]
        )
    }

    func testFetchModelsReturnsParsedIdentifiers() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "models" ]; then
          printf "grok-build\\ngrok-code\\n"
          exit 0
        fi
        exit 1
        """)

        let service = GrokModelsService(grokURL: grokURL)
        let models = try await service.fetchModels()

        XCTAssertEqual(models, ["grok-build", "grok-code"])
    }

    private func makeMockGrok(script: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokModelsServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tempDirectories.append(directory)

        let url = directory.appendingPathComponent("grok")
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
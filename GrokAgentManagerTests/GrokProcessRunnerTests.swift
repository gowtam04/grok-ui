import XCTest
@testable import GrokAgentManager

/// Phase 2 contract: `GrokProcessRunner` spawns one-shot grok commands with timeout and streaming support.
final class GrokProcessRunnerTests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() {
        for directory in tempDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        tempDirectories.removeAll()
        super.tearDown()
    }

    private func makeMockExecutable(
        name: String = "grok",
        script: String
    ) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokProcessRunnerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tempDirectories.append(directory)

        let url = directory.appendingPathComponent(name)
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    func testRunReturnsStdoutOnSuccess() async throws {
        let mockGrok = try makeMockExecutable(script: """
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          echo "grok version 9.9.9"
          exit 0
        fi
        exit 1
        """)

        let runner = GrokProcessRunner(grokURL: mockGrok)
        let result = try await runner.run(arguments: ["--version"])

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.stdout.contains("9.9.9"))
    }

    func testRunReturnsNonZeroExitCode() async throws {
        let mockGrok = try makeMockExecutable(script: """
        #!/bin/sh
        echo "error" >&2
        exit 2
        """)

        let runner = GrokProcessRunner(grokURL: mockGrok)
        let result = try await runner.run(arguments: ["--version"])

        XCTAssertEqual(result.exitCode, 2)
        XCTAssertTrue(result.stderr.contains("error"))
    }

    func testRunTimesOutForHungProcess() async throws {
        let mockGrok = try makeMockExecutable(script: """
        #!/bin/sh
        sleep 5
        """)

        let runner = GrokProcessRunner(grokURL: mockGrok, timeoutSeconds: 0.2)

        do {
            _ = try await runner.run(arguments: [])
            XCTFail("Expected timeout error")
        } catch let error as GrokProcessRunnerError {
            XCTAssertEqual(error, .timedOut(seconds: 0.2))
        } catch {
            XCTFail("Expected GrokProcessRunnerError.timedOut, got \(error)")
        }
    }

    func testRunStreamingYieldsLines() async throws {
        let mockGrok = try makeMockExecutable(script: """
        #!/bin/sh
        echo "line-one"
        echo "line-two"
        exit 0
        """)

        let runner = GrokProcessRunner(grokURL: mockGrok)
        var lines: [String] = []

        for try await line in runner.runStreaming(arguments: []) {
            lines.append(line)
        }

        XCTAssertEqual(lines, ["line-one", "line-two"])
    }
}
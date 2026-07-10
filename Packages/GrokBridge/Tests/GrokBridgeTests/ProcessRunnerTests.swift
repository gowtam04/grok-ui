import XCTest
import GrokBridge

/// Phase 2 tests for process configuration + `ProcessEvent` surface.
///
/// Full `Process` spawn/IO is integration territory (real subprocess). These tests
/// lock the pure public contract so implementers can wire `ProcessRunner` without
/// inventing event/config shapes.
///
/// Public surface under test (contract for implementers):
///
/// ```
/// public enum ProcessEvent: Equatable, Sendable {
///     case stdoutLine(String)
///     case stderrLine(String)
///     case exited(code: Int32)
/// }
///
/// public struct ProcessConfiguration: Equatable, Sendable {
///     public var executableURL: URL
///     public var arguments: [String]
///     public var currentDirectoryURL: URL?
///     public var environment: [String: String]?
///
///     public init(
///         executableURL: URL,
///         arguments: [String] = [],
///         currentDirectoryURL: URL? = nil,
///         environment: [String: String]? = nil
///     )
///
///     /// `grok --version` (api-design §1).
///     public static func versionCheck(executableURL: URL) -> ProcessConfiguration
///
///     /// `/bin/zsh -l -c 'which grok'` (api-design §1 Environment).
///     public static func loginShellWhichGrok(
///         shellURL: URL = URL(fileURLWithPath: "/bin/zsh")
///     ) -> ProcessConfiguration
/// }
///
/// public struct ProcessRunner: Sendable {
///     public init()
///     /// Spawns process with explicit executable URL; streams line events + exit.
///     /// Kill on task cancel. (Behavior verified by manual/integration smoke.)
///     public func run(
///         _ configuration: ProcessConfiguration
///     ) -> AsyncThrowingStream<ProcessEvent, Error>
/// }
///
/// public enum ProcessExitInterpretation {
///     public static func isSuccess(_ code: Int32) -> Bool  // true iff code == 0
/// }
/// ```
///
/// Integration note: `ProcessRunner.run` should use `configuration.executableURL`
/// (never PATH alone), read stdout/stderr as lines, emit `.exited`, and terminate
/// the child when the consuming task is cancelled. That path is not unit-tested here.
final class ProcessRunnerTests: XCTestCase {

    // MARK: - ProcessEvent

    func testProcessEventEquality() {
        XCTAssertEqual(ProcessEvent.stdoutLine("hello"), ProcessEvent.stdoutLine("hello"))
        XCTAssertNotEqual(ProcessEvent.stdoutLine("hello"), ProcessEvent.stdoutLine("world"))

        XCTAssertEqual(ProcessEvent.stderrLine("warn"), ProcessEvent.stderrLine("warn"))
        XCTAssertNotEqual(ProcessEvent.stderrLine("a"), ProcessEvent.stderrLine("b"))

        XCTAssertEqual(ProcessEvent.exited(code: 0), ProcessEvent.exited(code: 0))
        XCTAssertNotEqual(ProcessEvent.exited(code: 0), ProcessEvent.exited(code: 1))

        XCTAssertNotEqual(ProcessEvent.stdoutLine("x"), ProcessEvent.stderrLine("x"))
        XCTAssertNotEqual(ProcessEvent.stdoutLine("x"), ProcessEvent.exited(code: 0))
    }

    func testProcessEventExhaustiveness() {
        // Forces compile-time update when cases are added/renamed.
        let samples: [ProcessEvent] = [
            .stdoutLine("out"),
            .stderrLine("err"),
            .exited(code: 0),
        ]
        for event in samples {
            switch event {
            case .stdoutLine(let line):
                XCTAssertFalse(line.isEmpty)
            case .stderrLine(let line):
                XCTAssertFalse(line.isEmpty)
            case .exited(let code):
                XCTAssertEqual(code, 0)
            }
        }
        XCTAssertEqual(samples.count, 3)
    }

    // MARK: - ProcessConfiguration

    func testProcessConfigurationStoresFields() {
        let exe = URL(fileURLWithPath: "/opt/homebrew/bin/grok")
        let cwd = URL(fileURLWithPath: "/Users/dev/project", isDirectory: true)
        let env = ["PATH": "/usr/bin", "HOME": "/Users/dev"]

        let config = ProcessConfiguration(
            executableURL: exe,
            arguments: ["-p", "hi", "--output-format", "streaming-json"],
            currentDirectoryURL: cwd,
            environment: env
        )

        XCTAssertEqual(config.executableURL, exe)
        XCTAssertEqual(config.arguments, ["-p", "hi", "--output-format", "streaming-json"])
        XCTAssertEqual(config.currentDirectoryURL, cwd)
        XCTAssertEqual(config.environment, env)
    }

    func testProcessConfigurationDefaultsOptionalFieldsToNil() {
        let exe = URL(fileURLWithPath: "/usr/local/bin/grok")
        let config = ProcessConfiguration(executableURL: exe, arguments: ["--version"])

        XCTAssertEqual(config.executableURL, exe)
        XCTAssertEqual(config.arguments, ["--version"])
        XCTAssertNil(config.currentDirectoryURL)
        XCTAssertNil(config.environment)
    }

    func testProcessConfigurationEquality() {
        let exe = URL(fileURLWithPath: "/opt/homebrew/bin/grok")
        let a = ProcessConfiguration(executableURL: exe, arguments: ["--version"])
        let b = ProcessConfiguration(executableURL: exe, arguments: ["--version"])
        let c = ProcessConfiguration(executableURL: exe, arguments: ["login"])
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    // MARK: - Factories (pure argument construction)

    func testVersionCheckConfiguration() {
        let exe = URL(fileURLWithPath: "/opt/homebrew/bin/grok")
        let config = ProcessConfiguration.versionCheck(executableURL: exe)

        XCTAssertEqual(config.executableURL, exe)
        XCTAssertEqual(config.arguments, ["--version"])
        XCTAssertNil(config.currentDirectoryURL)
        // Version check should inherit process environment unless explicitly set.
        XCTAssertNil(config.environment)
    }

    func testLoginShellWhichGrokDefaultShell() {
        let config = ProcessConfiguration.loginShellWhichGrok()

        XCTAssertEqual(config.executableURL.path, "/bin/zsh")
        XCTAssertEqual(config.arguments, ["-l", "-c", "which grok"])
        XCTAssertNil(config.currentDirectoryURL)
        XCTAssertNil(config.environment)
    }

    func testLoginShellWhichGrokCustomShellURL() {
        let shell = URL(fileURLWithPath: "/bin/bash")
        let config = ProcessConfiguration.loginShellWhichGrok(shellURL: shell)

        XCTAssertEqual(config.executableURL, shell)
        XCTAssertEqual(config.arguments, ["-l", "-c", "which grok"])
    }

    // MARK: - Exit code interpretation helper (if provided)

    /// Prefer a small pure helper for “did version check succeed?” rather than
    /// requiring tests to spawn processes. Implement as:
    /// `ProcessExitInterpretation.isSuccess(_ code: Int32) -> Bool` **or**
    /// free function / static on `ProcessRunner`. Tests accept either via the
    /// documented `ProcessExitInterpretation` type.
    func testSuccessfulExitCodeIsZero() {
        XCTAssertTrue(ProcessExitInterpretation.isSuccess(0))
        XCTAssertFalse(ProcessExitInterpretation.isSuccess(1))
        XCTAssertFalse(ProcessExitInterpretation.isSuccess(127))
        XCTAssertFalse(ProcessExitInterpretation.isSuccess(-1))
    }

    // MARK: - ProcessRunner constructibility

    func testProcessRunnerCanBeInstantiated() {
        // Smoke: type exists and is usable as a value.
        // Streaming / spawn behavior is integration-tested (real subprocess), not unit-tested here.
        let runner = ProcessRunner()
        XCTAssertNotNil(Optional(runner))
    }

    func testProcessRunnerRunMethodExistsAndReturnsStreamType() {
        // Compile-time + smoke: `run` accepts ProcessConfiguration and yields
        // `AsyncThrowingStream<ProcessEvent, Error>`. Do not iterate here — real
        // spawn/IO belongs to integration/manual smoke.
        let runner = ProcessRunner()
        let config = ProcessConfiguration.versionCheck(
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/grok")
        )
        let stream: AsyncThrowingStream<ProcessEvent, Error> = runner.run(config)
        withExtendedLifetime(stream) {}
    }
}

import XCTest
import GrokBridge

/// Phase 2 tests for `GrokBinaryResolver`.
///
/// Public surface under test (contract for implementers):
///
/// ```
/// public protocol FileSystemChecking: Sendable {
///     func fileExists(at path: String) -> Bool
///     func isExecutableFile(at path: String) -> Bool
/// }
///
/// public protocol VersionChecking: Sendable {
///     func version(at path: String) async throws -> GrokVersion
/// }
///
/// public struct GrokVersion: Equatable, Sendable {
///     public let raw: String
///     public init(raw: String)
/// }
///
/// public struct ResolvedGrokBinary: Equatable, Sendable {
///     public let path: String
///     public let version: GrokVersion
/// }
///
/// public struct GrokBinaryResolver: Sendable {
///     public init(
///         fileSystem: FileSystemChecking,
///         versionChecker: VersionChecking,
///         homeDirectory: URL,
///         shellWhich: (@Sendable () async throws -> String?)? = nil
///     )
///     public func resolve(preferredPath: String?) async throws -> ResolvedGrokBinary
///     public func validate(path: String) async throws -> GrokVersion
/// }
///
/// public enum BridgeError: Error, Equatable, Sendable {
///     case binaryNotFound
///     case binaryMissing(path: String)
///     case binaryNotExecutable(path: String)
///     case versionCheckFailed(path: String, detail: String)
///     // …other cases allowed
/// }
/// ```
///
/// Detection order (`docs/requirements/authentication-and-settings.md`,
/// `component-design.md` §2.1):
/// 1. Settings / preferred path if provided **and** valid
/// 2. `~/.grok/bin/grok` (homeDirectory + `/.grok/bin/grok`)
/// 3. `/usr/local/bin/grok`
/// 4. `/opt/homebrew/bin/grok`
/// 5. login-shell `which grok` (injected `shellWhich`)
///
/// Valid path = exists + executable + `version(at:)` succeeds (`grok --version`).
final class GrokBinaryResolverTests: XCTestCase {

    private let home = URL(fileURLWithPath: "/Users/testuser", isDirectory: true)
    private var defaultInstallPath: String {
        home
            .appendingPathComponent(".grok")
            .appendingPathComponent("bin")
            .appendingPathComponent("grok")
            .path
    }

    private let usrLocal = "/usr/local/bin/grok"
    private let homebrew = "/opt/homebrew/bin/grok"
    private let sampleVersion = GrokVersion(raw: "grok 0.2.1")

    // MARK: - validate(path:)

    func testValidateRejectsMissingPath() async {
        let fs = StubFileSystem()
        let versions = StubVersionChecker()
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        await assertBridgeError(equals: .binaryMissing(path: "/missing/grok")) {
            try await resolver.validate(path: "/missing/grok")
        }
        XCTAssertTrue(versions.checkedPaths.isEmpty, "Must not version-check a missing path")
    }

    func testValidateRejectsNonExecutablePath() async {
        let path = "/opt/homebrew/bin/grok"
        let fs = StubFileSystem(existing: [path], executable: [])
        let versions = StubVersionChecker()
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        await assertBridgeError(equals: .binaryNotExecutable(path: path)) {
            try await resolver.validate(path: path)
        }
        XCTAssertTrue(versions.checkedPaths.isEmpty, "Must not version-check a non-executable path")
    }

    func testValidateRejectsWhenVersionCheckFails() async {
        let path = "/opt/homebrew/bin/grok"
        let fs = StubFileSystem(existing: [path], executable: [path])
        let versions = StubVersionChecker(results: [
            path: .failure(BridgeError.versionCheckFailed(path: path, detail: "exit 1")),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        await assertBridgeError(equals: .versionCheckFailed(path: path, detail: "exit 1")) {
            try await resolver.validate(path: path)
        }
        XCTAssertEqual(versions.checkedPaths, [path])
    }

    func testValidateReturnsVersionWhenPathIsGood() async throws {
        let path = "/opt/homebrew/bin/grok"
        let fs = StubFileSystem(existing: [path], executable: [path])
        let versions = StubVersionChecker(results: [
            path: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let version = try await resolver.validate(path: path)
        XCTAssertEqual(version, sampleVersion)
        XCTAssertEqual(version.raw, "grok 0.2.1")
        XCTAssertEqual(versions.checkedPaths, [path])
    }

    // MARK: - resolve — preferred path

    func testResolveUsesPreferredPathWhenValid() async throws {
        let preferred = "/custom/bin/grok"
        let fs = StubFileSystem(
            existing: [preferred, defaultInstallPath, usrLocal, homebrew],
            executable: [preferred, defaultInstallPath, usrLocal, homebrew]
        )
        let versions = StubVersionChecker(results: [
            preferred: .success(sampleVersion),
            defaultInstallPath: .success(GrokVersion(raw: "other")),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: preferred)

        XCTAssertEqual(resolved.path, preferred)
        XCTAssertEqual(resolved.version, sampleVersion)
        XCTAssertEqual(versions.checkedPaths, [preferred], "Must short-circuit on first valid path")
    }

    func testResolveFallsThroughWhenPreferredMissing() async throws {
        let preferred = "/custom/missing/grok"
        let fs = StubFileSystem(
            existing: [defaultInstallPath],
            executable: [defaultInstallPath]
        )
        let versions = StubVersionChecker(results: [
            defaultInstallPath: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: preferred)

        XCTAssertEqual(resolved.path, defaultInstallPath)
        XCTAssertEqual(resolved.version, sampleVersion)
        XCTAssertFalse(versions.checkedPaths.contains(preferred))
    }

    func testResolveFallsThroughWhenPreferredNotExecutable() async throws {
        let preferred = "/custom/bin/grok"
        let fs = StubFileSystem(
            existing: [preferred, usrLocal],
            executable: [usrLocal] // preferred exists but not executable
        )
        let versions = StubVersionChecker(results: [
            usrLocal: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: preferred)
        XCTAssertEqual(resolved.path, usrLocal)
    }

    func testResolveFallsThroughWhenPreferredVersionFails() async throws {
        let preferred = "/custom/bin/grok"
        let fs = StubFileSystem(
            existing: [preferred, homebrew],
            executable: [preferred, homebrew]
        )
        let versions = StubVersionChecker(results: [
            preferred: .failure(BridgeError.versionCheckFailed(path: preferred, detail: "bad")),
            homebrew: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: preferred)
        XCTAssertEqual(resolved.path, homebrew)
        XCTAssertEqual(versions.checkedPaths, [preferred, homebrew])
    }

    func testResolveTreatsNilAndBlankPreferredAsAbsent() async throws {
        let fs = StubFileSystem(existing: [homebrew], executable: [homebrew])
        let versions = StubVersionChecker(results: [
            homebrew: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let fromNil = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(fromNil.path, homebrew)

        let fromEmpty = try await resolver.resolve(preferredPath: "")
        XCTAssertEqual(fromEmpty.path, homebrew)

        let fromWhitespace = try await resolver.resolve(preferredPath: "   ")
        XCTAssertEqual(fromWhitespace.path, homebrew)
    }

    // MARK: - resolve — detection order

    func testResolvePrefersDefaultInstallOverUsrLocalAndHomebrew() async throws {
        let fs = StubFileSystem(
            existing: [defaultInstallPath, usrLocal, homebrew],
            executable: [defaultInstallPath, usrLocal, homebrew]
        )
        let versions = StubVersionChecker(results: [
            defaultInstallPath: .success(sampleVersion),
            usrLocal: .success(GrokVersion(raw: "usr")),
            homebrew: .success(GrokVersion(raw: "brew")),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(resolved.path, defaultInstallPath)
        XCTAssertEqual(versions.checkedPaths, [defaultInstallPath])
    }

    func testResolveUsesUsrLocalWhenDefaultInstallMissing() async throws {
        let fs = StubFileSystem(
            existing: [usrLocal, homebrew],
            executable: [usrLocal, homebrew]
        )
        let versions = StubVersionChecker(results: [
            usrLocal: .success(sampleVersion),
            homebrew: .success(GrokVersion(raw: "brew")),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(resolved.path, usrLocal)
        XCTAssertEqual(versions.checkedPaths, [usrLocal])
    }

    func testResolveUsesHomebrewWhenEarlierCandidatesMissing() async throws {
        let fs = StubFileSystem(existing: [homebrew], executable: [homebrew])
        let versions = StubVersionChecker(results: [
            homebrew: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(resolved.path, homebrew)
    }

    func testResolveSkipsNonExecutableCandidatesBeforeLaterMatch() async throws {
        let fs = StubFileSystem(
            existing: [defaultInstallPath, usrLocal, homebrew],
            executable: [usrLocal, homebrew] // default install present but not executable
        )
        let versions = StubVersionChecker(results: [
            usrLocal: .success(sampleVersion),
            homebrew: .success(GrokVersion(raw: "brew")),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(resolved.path, usrLocal)
        XCTAssertFalse(versions.checkedPaths.contains(defaultInstallPath))
    }

    func testResolveDetectionOrderAcrossMultipleVersionAttempts() async throws {
        // All candidates exist+executable; first two fail version, third succeeds.
        let fs = StubFileSystem(
            existing: [defaultInstallPath, usrLocal, homebrew],
            executable: [defaultInstallPath, usrLocal, homebrew]
        )
        let versions = StubVersionChecker(results: [
            defaultInstallPath: .failure(
                BridgeError.versionCheckFailed(path: defaultInstallPath, detail: "old")
            ),
            usrLocal: .failure(
                BridgeError.versionCheckFailed(path: usrLocal, detail: "old")
            ),
            homebrew: .success(sampleVersion),
        ])
        let resolver = makeResolver(fileSystem: fs, versionChecker: versions)

        let resolved = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(resolved.path, homebrew)
        XCTAssertEqual(
            versions.checkedPaths,
            [defaultInstallPath, usrLocal, homebrew]
        )
    }

    // MARK: - resolve — login shell which

    func testResolveUsesShellWhichAsLastResort() async throws {
        let shellPath = "/Users/testuser/n/bin/grok"
        let fs = StubFileSystem(existing: [shellPath], executable: [shellPath])
        let versions = StubVersionChecker(results: [
            shellPath: .success(sampleVersion),
        ])
        let shellCalls = CallCounter()
        let resolver = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: {
                shellCalls.increment()
                return shellPath
            }
        )

        let resolved = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(resolved.path, shellPath)
        XCTAssertEqual(shellCalls.count, 1)
        XCTAssertEqual(versions.checkedPaths, [shellPath])
    }

    func testResolveDoesNotCallShellWhichWhenEarlierCandidateValid() async throws {
        let fs = StubFileSystem(existing: [homebrew], executable: [homebrew])
        let versions = StubVersionChecker(results: [
            homebrew: .success(sampleVersion),
        ])
        let shellCalls = CallCounter()
        let resolver = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: {
                shellCalls.increment()
                return "/from/shell/grok"
            }
        )

        _ = try await resolver.resolve(preferredPath: nil)
        XCTAssertEqual(shellCalls.count, 0)
    }

    func testResolveFallsThroughWhenShellWhichReturnsNilOrBlank() async {
        let fs = StubFileSystem()
        let versions = StubVersionChecker()
        let resolverNil = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: { nil }
        )
        await assertBridgeError(equals: .binaryNotFound) {
            try await resolverNil.resolve(preferredPath: nil)
        }

        let resolverBlank = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: { "  " }
        )
        await assertBridgeError(equals: .binaryNotFound) {
            try await resolverBlank.resolve(preferredPath: nil)
        }
    }

    func testResolveFallsThroughWhenShellWhichPathInvalid() async {
        let shellPath = "/from/shell/not-executable"
        let fs = StubFileSystem(existing: [shellPath], executable: [])
        let versions = StubVersionChecker()
        let resolver = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: { shellPath }
        )

        await assertBridgeError(equals: .binaryNotFound) {
            try await resolver.resolve(preferredPath: nil)
        }
        XCTAssertTrue(versions.checkedPaths.isEmpty)
    }

    func testResolveThrowsBinaryNotFoundWhenShellWhichThrows() async {
        let fs = StubFileSystem()
        let versions = StubVersionChecker()
        let resolver = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: {
                throw BridgeError.versionCheckFailed(path: "which", detail: "shell failed")
            }
        )

        // Shell resolution is best-effort last resort; failure should surface as not found
        // (not propagate shell plumbing errors as the primary user-facing condition).
        await assertBridgeError(equals: .binaryNotFound) {
            try await resolver.resolve(preferredPath: nil)
        }
    }

    func testResolveThrowsBinaryNotFoundWhenNoCandidates() async {
        let fs = StubFileSystem()
        let versions = StubVersionChecker()
        let resolver = makeResolver(
            fileSystem: fs,
            versionChecker: versions,
            shellWhich: nil
        )

        await assertBridgeError(equals: .binaryNotFound) {
            try await resolver.resolve(preferredPath: nil)
        }
        XCTAssertTrue(versions.checkedPaths.isEmpty)
    }

    // MARK: - GrokVersion value type

    func testGrokVersionEquality() {
        XCTAssertEqual(GrokVersion(raw: "grok 0.2.1"), GrokVersion(raw: "grok 0.2.1"))
        XCTAssertNotEqual(GrokVersion(raw: "grok 0.2.1"), GrokVersion(raw: "grok 0.3.0"))
    }

    func testResolvedGrokBinaryEquality() {
        let a = ResolvedGrokBinary(path: homebrew, version: sampleVersion)
        let b = ResolvedGrokBinary(path: homebrew, version: GrokVersion(raw: "grok 0.2.1"))
        let c = ResolvedGrokBinary(path: usrLocal, version: sampleVersion)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    // MARK: - Helpers

    private func makeResolver(
        fileSystem: FileSystemChecking,
        versionChecker: VersionChecking,
        shellWhich: (@Sendable () async throws -> String?)? = nil
    ) -> GrokBinaryResolver {
        GrokBinaryResolver(
            fileSystem: fileSystem,
            versionChecker: versionChecker,
            homeDirectory: home,
            shellWhich: shellWhich
        )
    }

    private func assertBridgeError<T>(
        equals expected: BridgeError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ expression: () async throws -> T
    ) async {
        do {
            _ = try await expression()
            XCTFail("Expected BridgeError.\(expected), but no error was thrown", file: file, line: line)
        } catch let error as BridgeError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail(
                "Expected BridgeError.\(expected), got \(type(of: error)): \(error)",
                file: file,
                line: line
            )
        }
    }
}

// MARK: - Test doubles

private final class StubFileSystem: FileSystemChecking, @unchecked Sendable {
    var existing: Set<String>
    var executable: Set<String>

    init(existing: Set<String> = [], executable: Set<String> = []) {
        self.existing = existing
        self.executable = executable
    }

    func fileExists(at path: String) -> Bool {
        existing.contains(path)
    }

    func isExecutableFile(at path: String) -> Bool {
        executable.contains(path)
    }
}

private final class StubVersionChecker: VersionChecking, @unchecked Sendable {
    var results: [String: Result<GrokVersion, Error>]
    private(set) var checkedPaths: [String] = []

    init(results: [String: Result<GrokVersion, Error>] = [:]) {
        self.results = results
    }

    func version(at path: String) async throws -> GrokVersion {
        checkedPaths.append(path)
        guard let result = results[path] else {
            throw BridgeError.versionCheckFailed(path: path, detail: "no stub result for \(path)")
        }
        return try result.get()
    }
}

private final class CallCounter: @unchecked Sendable {
    private(set) var count = 0

    func increment() {
        count += 1
    }
}

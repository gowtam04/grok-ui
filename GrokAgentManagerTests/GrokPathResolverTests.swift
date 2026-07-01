import XCTest
@testable import GrokAgentManager

/// Phase 2 contract: `GrokPathResolver` resolves and validates the grok binary per detection order.
final class GrokPathResolverTests: XCTestCase {

    // MARK: - Test doubles (test file only)

    /// Simulates filesystem layout for detection-order tests without touching real install paths.
    private struct MockFilesystem {
        let homeDirectory: URL
        var executablePaths: Set<String> = []
        var existingNonExecutablePaths: Set<String> = []

        func pathExists(_ path: String) -> Bool {
            executablePaths.contains(path) || existingNonExecutablePaths.contains(path)
        }

        func pathIsExecutable(_ path: String) -> Bool {
            executablePaths.contains(path)
        }

        mutating func markExecutable(_ path: String) {
            executablePaths.insert(path)
            existingNonExecutablePaths.remove(path)
        }

        mutating func markExistingNonExecutable(_ path: String) {
            existingNonExecutablePaths.insert(path)
            executablePaths.remove(path)
        }

        var grokInHomePath: String {
            homeDirectory.appendingPathComponent(".grok/bin/grok").path
        }
    }

    private func makeResolver(
        filesystem: MockFilesystem,
        whichGrokResult: String? = nil
    ) -> GrokPathResolver {
        GrokPathResolver(
            homeDirectoryProvider: { filesystem.homeDirectory },
            fileExistsAtPath: { filesystem.pathExists($0) },
            isExecutableAtPath: { filesystem.pathIsExecutable($0) },
            whichGrokViaLoginShell: { whichGrokResult }
        )
    }

    private func makeMockGrokExecutable(
        name: String = "grok",
        versionOutput: String = "grok version 1.2.3-test",
        exitCode: Int32 = 0
    ) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokPathResolverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)

        let script: String
        if exitCode == 0 {
            script = """
            #!/bin/sh
            if [ "$1" = "--version" ]; then
              echo "\(versionOutput)"
              exit 0
            fi
            exit 1
            """
        } else {
            script = """
            #!/bin/sh
            echo "grok: unknown flag" >&2
            exit \(exitCode)
            """
        }

        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    // MARK: - resolve(configuredPath:)

    func testResolvePrefersValidConfiguredPathOverDefaults() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExecutable(filesystem.grokInHomePath)
        filesystem.markExecutable("/usr/local/bin/grok")

        let configured = "/custom/path/to/grok"
        filesystem.markExecutable(configured)

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: configured)

        XCTAssertEqual(resolved?.path, configured)
    }

    func testResolveDetectionOrderHomeGrokBeforeUsrLocal() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExecutable(filesystem.grokInHomePath)
        filesystem.markExecutable("/usr/local/bin/grok")
        filesystem.markExecutable("/opt/homebrew/bin/grok")

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertEqual(resolved?.path, filesystem.grokInHomePath)
    }

    func testResolveDetectionOrderUsrLocalBeforeHomebrew() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExecutable("/usr/local/bin/grok")
        filesystem.markExecutable("/opt/homebrew/bin/grok")

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertEqual(resolved?.path, "/usr/local/bin/grok")
    }

    func testResolveDetectionOrderHomebrewBeforeLoginShellWhich() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExecutable("/opt/homebrew/bin/grok")

        let shellGrok = "/shell/path/grok"
        let resolver = makeResolver(filesystem: filesystem, whichGrokResult: shellGrok)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertEqual(resolved?.path, "/opt/homebrew/bin/grok")
    }

    func testResolveFallsBackToLoginShellWhichAsLastResort() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        let shellGrok = "/Users/test/.local/bin/grok"
        filesystem.markExecutable(shellGrok)

        let resolver = makeResolver(filesystem: filesystem, whichGrokResult: shellGrok)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertEqual(resolved?.path, shellGrok)
    }

    func testResolveInvalidConfiguredPathFallsThroughToHomeGrok() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        let invalidConfigured = "/missing/grok"
        filesystem.markExistingNonExecutable(invalidConfigured)
        filesystem.markExecutable(filesystem.grokInHomePath)

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: invalidConfigured)

        XCTAssertEqual(resolved?.path, filesystem.grokInHomePath)
    }

    func testResolveNonexistentConfiguredPathFallsThroughToNextCandidate() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExecutable("/usr/local/bin/grok")

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: "/does/not/exist/grok")

        XCTAssertEqual(resolved?.path, "/usr/local/bin/grok")
    }

    func testResolveReturnsNilWhenNoCandidatesExist() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        let filesystem = MockFilesystem(homeDirectory: home)

        let resolver = makeResolver(filesystem: filesystem, whichGrokResult: nil)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertNil(resolved)
    }

    func testResolveEmptyConfiguredPathSkipsUserSettingAndUsesDefaults() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExecutable(filesystem.grokInHomePath)

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: "")

        XCTAssertEqual(resolved?.path, filesystem.grokInHomePath)
    }

    func testResolveSkipsNonExecutableFileAtCandidatePath() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        filesystem.markExistingNonExecutable(filesystem.grokInHomePath)
        filesystem.markExecutable("/usr/local/bin/grok")

        let resolver = makeResolver(filesystem: filesystem)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertEqual(resolved?.path, "/usr/local/bin/grok")
    }

    // MARK: - detectDefault()

    func testDetectDefaultIgnoresConfiguredPathAndUsesHomeGrok() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        let configuredOnly = "/only/in/settings/grok"
        filesystem.markExecutable(configuredOnly)
        filesystem.markExecutable(filesystem.grokInHomePath)

        let resolver = makeResolver(filesystem: filesystem)
        let detected = await resolver.detectDefault()

        XCTAssertEqual(detected?.path, filesystem.grokInHomePath)
    }

    func testDetectDefaultReturnsNilWhenNoDefaultCandidatesExist() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        let filesystem = MockFilesystem(homeDirectory: home)

        let resolver = makeResolver(filesystem: filesystem, whichGrokResult: nil)
        let detected = await resolver.detectDefault()

        XCTAssertNil(detected)
    }

    func testDetectDefaultUsesLoginShellWhichWhenFixedPathsMissing() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        var filesystem = MockFilesystem(homeDirectory: home)
        let shellGrok = "/opt/homebrew/bin/grok-from-shell"
        filesystem.markExecutable(shellGrok)

        let resolver = makeResolver(filesystem: filesystem, whichGrokResult: shellGrok)
        let detected = await resolver.detectDefault()

        XCTAssertEqual(detected?.path, shellGrok)
    }

    func testResolveShellWhichNonExecutableReturnsNil() async {
        let home = URL(fileURLWithPath: "/mock/home", isDirectory: true)
        let filesystem = MockFilesystem(homeDirectory: home)
        let shellGrok = "/shell/non-executable/grok"

        let resolver = makeResolver(filesystem: filesystem, whichGrokResult: shellGrok)
        let resolved = await resolver.resolve(configuredPath: nil)

        XCTAssertNil(resolved)
    }

    // MARK: - validate(at:)

    func testValidateReturnsVersionStringFromMockExecutable() async throws {
        let mockGrok = try makeMockGrokExecutable(versionOutput: "grok version 2.0.0-beta")
        let resolver = GrokPathResolver()

        let version = try await resolver.validate(at: mockGrok)

        XCTAssertTrue(
            version.contains("2.0.0-beta"),
            "validate(at:) should return stdout from `grok --version`; got: \(version)"
        )
    }

    func testValidateThrowsWhenExecutableFailsVersionCheck() async throws {
        let mockGrok = try makeMockGrokExecutable(exitCode: 1)
        let resolver = GrokPathResolver()

        do {
            _ = try await resolver.validate(at: mockGrok)
            XCTFail("validate(at:) should throw when `grok --version` exits non-zero")
        } catch let error as GrokPathResolverError {
            switch error {
            case .versionCheckFailed:
                break
            default:
                XCTFail("Expected .versionCheckFailed, got \(error)")
            }
        } catch {
            XCTFail("Expected GrokPathResolverError.versionCheckFailed, got \(error)")
        }
    }

    func testValidateThrowsForNonExecutableFile() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokPathResolverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let plainFile = directory.appendingPathComponent("grok")
        try "not a binary".write(to: plainFile, atomically: true, encoding: .utf8)

        let resolver = GrokPathResolver()

        do {
            _ = try await resolver.validate(at: plainFile)
            XCTFail("validate(at:) should throw for a non-executable file")
        } catch let error as GrokPathResolverError {
            switch error {
            case .notExecutable:
                break
            default:
                XCTFail("Expected .notExecutable, got \(error)")
            }
        } catch {
            XCTFail("Expected GrokPathResolverError.notExecutable, got \(error)")
        }
    }
}
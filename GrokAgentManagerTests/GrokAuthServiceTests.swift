import XCTest
@testable import GrokAgentManager

/// Phase 8 contract: `GrokAuthService` validates auth.json presence and `grok models` exit 0.
final class GrokAuthServiceTests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() {
        for directory in tempDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        tempDirectories.removeAll()
        super.tearDown()
    }

    private func makeTempDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokAuthServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tempDirectories.append(directory)
        return directory
    }

    private func makeMockGrok(script: String, name: String = "grok") throws -> URL {
        let directory = try makeTempDirectory()
        let url = directory.appendingPathComponent(name)
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func makeAuthService(
        grokURL: URL?,
        authFileURL: URL,
        fileExistsAtPath: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> GrokAuthService {
        GrokAuthService(
            grokURL: grokURL,
            authFileURL: authFileURL,
            fileExistsAtPath: fileExistsAtPath,
            makeRunner: { url, timeout in
                GrokProcessRunner(grokURL: url, timeoutSeconds: timeout)
            }
        )
    }

    // MARK: - checkAuth

    func testCheckAuthReturnsNotAuthenticatedWhenAuthFileMissing() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        exit 0
        """)
        let authFile = try makeTempDirectory().appendingPathComponent("auth.json")

        let service = makeAuthService(grokURL: grokURL, authFileURL: authFile)
        let state = await service.checkAuth()

        XCTAssertEqual(state, .notAuthenticated)
    }

    func testCheckAuthReturnsAuthenticatedWhenAuthFileExistsAndModelsSucceeds() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          echo "grok version 1.0.0"
          exit 0
        fi
        if [ "$1" = "models" ]; then
          echo "grok-build"
          exit 0
        fi
        exit 1
        """)

        let authDirectory = try makeTempDirectory()
        let authFile = authDirectory.appendingPathComponent("auth.json")
        try "{}".write(to: authFile, atomically: true, encoding: .utf8)

        let service = makeAuthService(
            grokURL: grokURL,
            authFileURL: authFile,
            fileExistsAtPath: { path in path == authFile.path }
        )
        let state = await service.checkAuth()

        XCTAssertEqual(state, .authenticated(grokVersion: "grok version 1.0.0"))
    }

    func testCheckAuthReturnsNotAuthenticatedWhenModelsFails() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          echo "grok version 1.0.0"
          exit 0
        fi
        if [ "$1" = "models" ]; then
          echo "auth expired" >&2
          exit 1
        fi
        exit 1
        """)

        let authDirectory = try makeTempDirectory()
        let authFile = authDirectory.appendingPathComponent("auth.json")
        try "{}".write(to: authFile, atomically: true, encoding: .utf8)

        let service = makeAuthService(
            grokURL: grokURL,
            authFileURL: authFile,
            fileExistsAtPath: { path in path == authFile.path }
        )
        let state = await service.checkAuth()

        XCTAssertEqual(state, .notAuthenticated)
    }

    func testCheckAuthReturnsErrorWhenGrokNotConfigured() async throws {
        let authFile = try makeTempDirectory().appendingPathComponent("auth.json")
        let service = makeAuthService(grokURL: nil, authFileURL: authFile)

        let state = await service.checkAuth()

        XCTAssertEqual(state, .error("Grok CLI is not configured."))
    }

    // MARK: - login / logout

    func testLoginSpawnsGrokLoginSubprocess() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "login" ]; then
          exit 0
        fi
        exit 1
        """)

        let authFile = try makeTempDirectory().appendingPathComponent("auth.json")
        let service = makeAuthService(grokURL: grokURL, authFileURL: authFile)

        try await service.login()
    }

    func testLoginThrowsWhenSubprocessFails() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "login" ]; then
          echo "cancelled" >&2
          exit 1
        fi
        exit 1
        """)

        let authFile = try makeTempDirectory().appendingPathComponent("auth.json")
        let service = makeAuthService(grokURL: grokURL, authFileURL: authFile)

        do {
            try await service.login()
            XCTFail("Expected login to throw")
        } catch let error as GrokAuthServiceError {
            XCTAssertEqual(error, .loginFailed("cancelled"))
        }
    }

    func testLogoutSpawnsGrokLogoutSubprocess() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "logout" ]; then
          exit 0
        fi
        exit 1
        """)

        let authFile = try makeTempDirectory().appendingPathComponent("auth.json")
        let service = makeAuthService(grokURL: grokURL, authFileURL: authFile)

        try await service.logout()
    }

    func testLoginThrowsWhenGrokNotConfigured() async throws {
        let authFile = try makeTempDirectory().appendingPathComponent("auth.json")
        let service = makeAuthService(grokURL: nil, authFileURL: authFile)

        do {
            try await service.login()
            XCTFail("Expected grokNotConfigured")
        } catch let error as GrokAuthServiceError {
            XCTAssertEqual(error, .grokNotConfigured)
        }
    }
}
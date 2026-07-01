import XCTest
@testable import GrokAgentManager

/// Phase 2 contract: `SettingsViewModel` surfaces launch validation and path mismatch without clearing global state on failure.
@MainActor
final class SettingsViewModelTests: XCTestCase {

    private var suiteName: String!
    private var userDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "GrokAgentManagerTests.\(UUID().uuidString)"
        userDefaults = UserDefaults(suiteName: suiteName)!
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        userDefaults.removePersistentDomain(forName: suiteName)
        userDefaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeViewModel(
        settingsStore: SettingsStore,
        filesystem: MockFilesystem,
        onGrokResolved: @escaping (URL?, String?) -> Void = { _, _ in }
    ) -> SettingsViewModel {
        let resolver = GrokPathResolver(
            homeDirectoryProvider: { filesystem.homeDirectory },
            fileExistsAtPath: { filesystem.pathExists($0) },
            isExecutableAtPath: { filesystem.pathIsExecutable($0) },
            whichGrokViaLoginShell: { nil }
        )
        return SettingsViewModel(
            settingsStore: settingsStore,
            pathResolver: resolver,
            onGrokResolved: onGrokResolved
        )
    }

    func testBootstrapShowsLaunchVersionWhenPathMatches() async {
        let store = SettingsStore(userDefaults: userDefaults)
        store.settings.grokPath = "/mock/grok"
        store.save()

        var filesystem = MockFilesystem(homeDirectory: URL(fileURLWithPath: "/mock/home", isDirectory: true))
        filesystem.markExecutable("/mock/grok")

        let viewModel = makeViewModel(settingsStore: store, filesystem: filesystem)
        let launchURL = URL(fileURLWithPath: "/mock/grok")

        await viewModel.bootstrap(launchResolvedPath: launchURL, launchVersion: "grok version 1.0.0")

        XCTAssertEqual(viewModel.displayVersion, "grok version 1.0.0")
        XCTAssertEqual(viewModel.testStatus, .succeeded)
    }

    func testBootstrapShowsPathMismatchWhenSavedPathInvalid() async {
        var store = SettingsStore(userDefaults: userDefaults)
        store.settings.grokPath = "/saved/invalid/grok"
        store.save()

        var filesystem = MockFilesystem(homeDirectory: URL(fileURLWithPath: "/mock/home", isDirectory: true))
        filesystem.markExecutable(filesystem.grokInHomePath)

        let viewModel = makeViewModel(settingsStore: store, filesystem: filesystem)

        await viewModel.bootstrap(launchResolvedPath: nil, launchVersion: nil)

        XCTAssertNotNil(viewModel.pathMismatchNotice)
        XCTAssertEqual(viewModel.grokPathText, filesystem.grokInHomePath)
        XCTAssertEqual(store.settings.grokPath, "/saved/invalid/grok")
    }

    func testTestConnectionFailureDoesNotClearGlobalState() async throws {
        var store = SettingsStore(userDefaults: userDefaults)
        store.settings.grokPath = "/valid/grok"
        store.save()

        var filesystem = MockFilesystem(homeDirectory: URL(fileURLWithPath: "/mock/home", isDirectory: true))
        filesystem.markExecutable("/valid/grok")

        var resolvedCalls: [(URL?, String?)] = []
        let viewModel = makeViewModel(settingsStore: store, filesystem: filesystem) { url, version in
            resolvedCalls.append((url, version))
        }

        await viewModel.bootstrap(
            launchResolvedPath: URL(fileURLWithPath: "/valid/grok"),
            launchVersion: "grok version 1.0.0"
        )

        viewModel.grokPathText = "/definitely/not/executable"
        await viewModel.testConnection()

        XCTAssertEqual(viewModel.testStatus, .failed)
        XCTAssertEqual(resolvedCalls.count, 0, "Failed test must not invoke onGrokResolved and clear global app state")
        XCTAssertNil(viewModel.displayVersion, "Version badge clears when exploring a new unvalidated path")
    }

    func testTestConnectionSuccessPersistsPathAndUpdatesGlobalState() async throws {
        let store = SettingsStore(userDefaults: userDefaults)
        let mockGrok = try makeMockGrokExecutable()

        var resolvedURL: URL?
        var resolvedVersion: String?
        let viewModel = SettingsViewModel(settingsStore: store) { url, version in
            resolvedURL = url
            resolvedVersion = version
        }

        viewModel.grokPathText = mockGrok.path
        await viewModel.testConnection()

        XCTAssertEqual(viewModel.testStatus, .succeeded)
        XCTAssertNotNil(viewModel.validatedVersion)
        XCTAssertEqual(store.settings.grokPath, mockGrok.path)
        XCTAssertEqual(resolvedURL, mockGrok)
        XCTAssertNotNil(resolvedVersion)
    }

    // MARK: - Helpers

    private struct MockFilesystem {
        let homeDirectory: URL
        var executablePaths: Set<String> = []

        var grokInHomePath: String {
            homeDirectory.appendingPathComponent(".grok/bin/grok").path
        }

        func pathExists(_ path: String) -> Bool {
            executablePaths.contains(path)
        }

        func pathIsExecutable(_ path: String) -> Bool {
            executablePaths.contains(path)
        }

        mutating func markExecutable(_ path: String) {
            executablePaths.insert(path)
        }
    }

    private func makeMockGrokExecutable() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SettingsViewModelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("grok")

        let script = """
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          echo "grok version 3.3.3"
          exit 0
        fi
        exit 1
        """

        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
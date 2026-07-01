import XCTest
@testable import GrokAgentManager

/// Phase 8 contract: guided onboarding gates steps on grok validation and auth.
@MainActor
final class OnboardingViewModelTests: XCTestCase {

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
            .appendingPathComponent("OnboardingViewModelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tempDirectories.append(directory)
        return directory
    }

    private func makeMockGrok(script: String) throws -> URL {
        let directory = try makeTempDirectory()
        let url = directory.appendingPathComponent("grok")
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func makeViewModel(
        settingsStore: SettingsStore = SettingsStore(userDefaults: UserDefaults(suiteName: "OnboardingViewModelTests-\(UUID().uuidString)")!),
        authService: GrokAuthService? = nil,
        grokURL: URL? = nil
    ) -> OnboardingViewModel {
        let service = authService ?? GrokAuthService(grokURL: grokURL)
        return OnboardingViewModel(
            settingsStore: settingsStore,
            authService: service,
            onGrokResolved: { _, _ in },
            onAuthStateChanged: { _ in },
            onComplete: {}
        )
    }

    func testCanAdvanceFromFindGrokRequiresSuccessfulTest() {
        let viewModel = makeViewModel()
        viewModel.testStatus = .idle
        viewModel.validatedVersion = nil

        XCTAssertFalse(viewModel.canAdvanceFromFindGrok)

        viewModel.testStatus = .succeeded
        viewModel.validatedVersion = "grok version 1.0.0"

        XCTAssertTrue(viewModel.canAdvanceFromFindGrok)
    }

    func testCanAdvanceFromSignInRequiresAuthentication() {
        let viewModel = makeViewModel()
        viewModel.updateAuthState(.notAuthenticated)

        XCTAssertFalse(viewModel.canAdvanceFromSignIn)

        viewModel.updateAuthState(.authenticated(grokVersion: "grok version 1.0.0"))

        XCTAssertTrue(viewModel.canAdvanceFromSignIn)
    }

    func testGoForwardFromSignInStaysWhenNotAuthenticated() {
        let viewModel = makeViewModel()
        viewModel.currentStep = .signIn
        viewModel.updateAuthState(.notAuthenticated)

        viewModel.goForward()

        XCTAssertEqual(viewModel.currentStep, .signIn)
    }

    func testGoForwardFromSignInAdvancesWhenAuthenticated() {
        let viewModel = makeViewModel()
        viewModel.currentStep = .signIn
        viewModel.updateAuthState(.authenticated(grokVersion: "grok version 1.0.0"))

        viewModel.goForward()

        XCTAssertEqual(viewModel.currentStep, .defaultFolder)
    }

    func testCompleteSetupPersistsHasCompletedSetupFlag() {
        let defaults = UserDefaults(suiteName: "OnboardingViewModelTests-\(UUID().uuidString)")!
        let store = SettingsStore(userDefaults: defaults)
        var completed = false

        let viewModel = OnboardingViewModel(
            settingsStore: store,
            authService: GrokAuthService(grokURL: nil),
            onGrokResolved: { _, _ in },
            onAuthStateChanged: { _ in },
            onComplete: { completed = true }
        )

        viewModel.completeSetup()

        XCTAssertTrue(store.settings.hasCompletedSetup)
        XCTAssertTrue(completed)
    }

    func testTestGrokConnectionUpdatesValidatedVersionOnSuccess() async throws {
        let grokURL = try makeMockGrok(script: """
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          echo "grok version 2.0.0"
          exit 0
        fi
        exit 1
        """)

        let defaults = UserDefaults(suiteName: "OnboardingViewModelTests-\(UUID().uuidString)")!
        let store = SettingsStore(userDefaults: defaults)
        let viewModel = makeViewModel(settingsStore: store, grokURL: grokURL)
        viewModel.grokPathText = grokURL.path

        await viewModel.testGrokConnection()

        XCTAssertEqual(viewModel.testStatus, .succeeded)
        XCTAssertEqual(viewModel.validatedVersion, "grok version 2.0.0")
        XCTAssertEqual(store.settings.grokPath, grokURL.path)
    }

    func testSkipCurrentStepOnlyAdvancesOptionalAgent() {
        let viewModel = makeViewModel()
        viewModel.currentStep = .optionalAgent

        viewModel.skipCurrentStep()

        XCTAssertEqual(viewModel.currentStep, .done)

        viewModel.currentStep = .signIn
        viewModel.skipCurrentStep()

        XCTAssertEqual(viewModel.currentStep, .signIn)
    }
}
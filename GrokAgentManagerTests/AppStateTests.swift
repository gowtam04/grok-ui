import XCTest
@testable import GrokAgentManager

/// Phase 1 contract: `AppState` drives shell navigation via `selectedSidebarItem`.
final class AppStateTests: XCTestCase {

    func testDefaultSelectedSidebarItemIsSessions() {
        let state = AppState()

        XCTAssertEqual(
            state.selectedSidebarItem,
            .sessions,
            "Default main content is Chat (Sessions); sidebar nav should start on .sessions"
        )
    }

    func testSelectingAgentsUpdatesSelectedSidebarItem() {
        let state = AppState()

        state.selectedSidebarItem = .agents

        XCTAssertEqual(state.selectedSidebarItem, .agents)
    }

    func testSelectingSettingsUpdatesSelectedSidebarItem() {
        let state = AppState()

        state.selectedSidebarItem = .settings

        XCTAssertEqual(state.selectedSidebarItem, .settings)
    }

    func testSwitchingFromAgentsToSettingsUpdatesSelection() {
        let state = AppState()
        state.selectedSidebarItem = .agents

        state.selectedSidebarItem = .settings

        XCTAssertEqual(state.selectedSidebarItem, .settings)
    }

    func testFullNavigationCycleSessionsAgentsSettingsSessions() {
        let state = AppState()
        XCTAssertEqual(state.selectedSidebarItem, .sessions)

        state.selectedSidebarItem = .agents
        XCTAssertEqual(state.selectedSidebarItem, .agents)

        state.selectedSidebarItem = .settings
        XCTAssertEqual(state.selectedSidebarItem, .settings)

        state.selectedSidebarItem = .sessions
        XCTAssertEqual(state.selectedSidebarItem, .sessions)
    }

    func testReassigningSameSidebarItemIsIdempotent() {
        let state = AppState()
        state.selectedSidebarItem = .agents

        state.selectedSidebarItem = .agents

        XCTAssertEqual(state.selectedSidebarItem, .agents)
    }

    func testAuthStateDefaultsToUnknown() {
        let state = AppState()

        XCTAssertEqual(
            state.authState,
            .unknown,
            "Phase 1 stub: auth not wired yet; default should be .unknown until GrokAuthService (Phase 8)"
        )
    }

    func testShowOnboardingDefaultsToFalse() {
        let state = AppState()

        XCTAssertFalse(
            state.showOnboarding,
            "Phase 1 stub: onboarding not wired yet; default should be false until Phase 8"
        )
    }

    func testShowOnboardingCanBeToggled() {
        let state = AppState()

        state.showOnboarding = true
        XCTAssertTrue(state.showOnboarding)

        state.showOnboarding = false
        XCTAssertFalse(state.showOnboarding)
    }

    // MARK: - Phase 2: grok resolution banner stub

    func testGrokFoundDefaultsToFalseUntilResolved() {
        let state = AppState()

        XCTAssertFalse(
            state.grokFound,
            "Phase 2: grok binary not verified at init; banner stub should assume not found until resolution succeeds"
        )
    }

    func testGrokFoundUpdatesWhenBinaryIsResolved() {
        let state = AppState()

        state.grokFound = true

        XCTAssertTrue(state.grokFound)
    }

    func testGrokFoundUpdatesWhenBinaryIsMissing() {
        let state = AppState()
        state.grokFound = true

        state.grokFound = false

        XCTAssertFalse(state.grokFound)
    }

    func testResolvedGrokPathDefaultsToNil() {
        let state = AppState()

        XCTAssertNil(
            state.resolvedGrokPath,
            "Phase 2: resolved path should be nil until GrokPathResolver succeeds"
        )
    }

    func testResolvedGrokPathStoresValidatedBinaryURL() {
        let state = AppState()
        let grokURL = URL(fileURLWithPath: "/Users/test/.grok/bin/grok")

        state.resolvedGrokPath = grokURL
        state.grokFound = true

        XCTAssertEqual(state.resolvedGrokPath, grokURL)
        XCTAssertTrue(state.grokFound)
    }

    func testGrokVersionDefaultsToNil() {
        let state = AppState()

        XCTAssertNil(
            state.grokVersion,
            "Phase 2: version label should be nil until validate(at:) succeeds"
        )
    }

    func testGrokVersionStoresValidatedVersionString() {
        let state = AppState()
        let grokURL = URL(fileURLWithPath: "/Users/test/.grok/bin/grok")

        state.resolvedGrokPath = grokURL
        state.grokFound = true
        state.grokVersion = "grok version 1.2.3"

        XCTAssertEqual(state.grokVersion, "grok version 1.2.3")
    }
}
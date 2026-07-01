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
}
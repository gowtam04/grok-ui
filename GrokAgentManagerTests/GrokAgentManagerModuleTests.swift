import XCTest
@testable import GrokAgentManager

/// Phase 1 smoke tests: test target links against app module; core navigation types are exported.
final class GrokAgentManagerModuleTests: XCTestCase {

    func testAppModuleImportsAndCoreTypesAreAvailable() {
        let sidebarItem: SidebarItem = .sessions
        let state = AppState()

        XCTAssertEqual(sidebarItem, .sessions)
        XCTAssertEqual(state.selectedSidebarItem, .sessions)
    }

    func testSelectedSidebarItemIsMutable() {
        let state = AppState()
        state.selectedSidebarItem = .settings

        XCTAssertEqual(state.selectedSidebarItem, .settings)
    }

    func testAuthStateEnumIsAvailableForAppStateStub() {
        let state = AppState()

        XCTAssertEqual(state.authState, .unknown)

        state.authState = .notAuthenticated
        XCTAssertEqual(state.authState, .notAuthenticated)
    }
}
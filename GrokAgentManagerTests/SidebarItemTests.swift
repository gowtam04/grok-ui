import XCTest
@testable import GrokAgentManager

/// Phase 1 contract: `SidebarItem` matches IA — Sessions, Agents, Settings.
final class SidebarItemTests: XCTestCase {

    func testCaseIterableContainsExactlyThreeItems() {
        XCTAssertEqual(
            SidebarItem.allCases.count,
            3,
            "Sidebar IA: Sessions, Agents, Settings — no extra nav items in Phase 1"
        )
    }

    func testAllCasesMatchInformationArchitecture() {
        let expected: Set<SidebarItem> = [.sessions, .agents, .settings]

        XCTAssertEqual(Set(SidebarItem.allCases), expected)
    }

    func testRawValuesMatchCaseNames() {
        XCTAssertEqual(SidebarItem.sessions.rawValue, "sessions")
        XCTAssertEqual(SidebarItem.agents.rawValue, "agents")
        XCTAssertEqual(SidebarItem.settings.rawValue, "settings")
    }

    func testEquatableSameCasesAreEqual() {
        XCTAssertEqual(SidebarItem.sessions, SidebarItem.sessions)
        XCTAssertEqual(SidebarItem.agents, SidebarItem.agents)
        XCTAssertEqual(SidebarItem.settings, SidebarItem.settings)
    }

    func testEquatableDifferentCasesAreNotEqual() {
        XCTAssertNotEqual(SidebarItem.sessions, SidebarItem.agents)
        XCTAssertNotEqual(SidebarItem.agents, SidebarItem.settings)
        XCTAssertNotEqual(SidebarItem.sessions, SidebarItem.settings)
    }

    func testCaseIterableOrderIsSessionsAgentsSettings() {
        XCTAssertEqual(SidebarItem.allCases, [.sessions, .agents, .settings])
    }
}
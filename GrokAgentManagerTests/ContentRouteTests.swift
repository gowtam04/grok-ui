import XCTest
@testable import GrokAgentManager

/// Phase 1 contract: sidebar selection maps to placeholder content routes.
/// Implementer: `GrokAgentManager/UI/Shell/ContentRouterView.swift` + routing helper.
final class ContentRouteTests: XCTestCase {

    func testSessionsRouteMapsToChatPlaceholder() {
        XCTAssertEqual(ContentRoute.route(for: .sessions), .chat)
    }

    func testAgentsRouteMapsToAgentsPlaceholder() {
        XCTAssertEqual(ContentRoute.route(for: .agents), .agents)
    }

    func testSettingsRouteMapsToSettingsPlaceholder() {
        XCTAssertEqual(ContentRoute.route(for: .settings), .settings)
    }

    func testAllSidebarItemsHaveDistinctContentRoutes() {
        let routes = SidebarItem.allCases.map { ContentRoute.route(for: $0) }
        XCTAssertEqual(Set(routes).count, SidebarItem.allCases.count)
    }
}
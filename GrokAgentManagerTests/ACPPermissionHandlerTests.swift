import XCTest
@testable import GrokAgentManager

/// Phase 6 contract: `ACPPermissionHandler` stub approves when auto-approve is on, denies otherwise.
final class ACPPermissionHandlerTests: XCTestCase {

    func testHandleApprovesWhenAutoApproveEnabled() async {
        let handler = ACPPermissionHandler(autoApprove: true)
        let request = PermissionRequest(tool: "Bash", description: "Run ls")

        let outcome = await handler.handle(request)

        XCTAssertEqual(outcome, .approved)
    }

    func testHandleDeniesWhenAutoApproveDisabled() async {
        let handler = ACPPermissionHandler(autoApprove: false)
        let request = PermissionRequest(tool: "Bash", description: "Run rm -rf /")

        let outcome = await handler.handle(request)

        XCTAssertEqual(outcome, .denied)
    }

    func testDefaultInitializerApproves() async {
        let handler = ACPPermissionHandler()
        let request = PermissionRequest(tool: "Read", description: "Read README.md")

        let outcome = await handler.handle(request)

        XCTAssertEqual(outcome, .approved)
    }
}
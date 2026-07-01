import XCTest
@testable import GrokAgentManager

final class UserFacingErrorMapperTests: XCTestCase {
    func testMapsACPClientProcessTerminated() {
        let mapped = UserFacingErrorMapper.map(ACPClientError.processTerminated)

        XCTAssertEqual(mapped.title, "Grok disconnected")
        XCTAssertTrue(mapped.message.contains("unexpectedly"))
    }

    func testMapsACPClientRPCErrorWithMessage() {
        let mapped = UserFacingErrorMapper.map(
            ACPClientError.rpcError(code: 3, message: "Session failed to load")
        )

        XCTAssertEqual(mapped.title, "Grok request failed")
        XCTAssertEqual(mapped.message, "Session failed to load")
    }

    func testMapsSessionCoordinatorNoActiveSession() {
        let mapped = UserFacingErrorMapper.map(SessionCoordinatorError.noActiveSession)

        XCTAssertEqual(mapped.title, "No active session")
    }

    func testMapsSessionCoordinatorGrokSessionNotAttached() {
        let mapped = UserFacingErrorMapper.map(SessionCoordinatorError.grokSessionNotAttached)

        XCTAssertEqual(mapped.title, "Session not connected")
        XCTAssertTrue(mapped.message.contains("Restart Session"))
    }

    func testMessageCombinesTitleAndDetail() {
        let message = UserFacingErrorMapper.message(
            for: SessionCoordinatorError.agentNotFound(name: "missing")
        )

        XCTAssertTrue(message.contains("Agent not found"))
        XCTAssertTrue(message.contains("missing"))
    }
}
import XCTest
@testable import GrokAgentManager

@MainActor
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

    func testHandleACPRequestAutoSelectsAllowOnce() async {
        let handler = ACPPermissionHandler(autoApprove: true)
        let params = RequestPermissionParams(
            sessionId: "sess-1",
            toolCall: RequestPermissionToolCall(toolCallId: "tc-1", tool: "Bash", title: "Run ls"),
            options: [
                PermissionOption(optionId: "allow-once", name: "Allow once", kind: "allow_once"),
                PermissionOption(optionId: "reject-once", name: "Reject", kind: "reject_once"),
            ]
        )

        let result = await handler.handleACPRequest(id: .int(5), params: params)

        XCTAssertEqual(
            result,
            RequestPermissionResult(outcome: .selected(optionId: "allow-once"))
        )
    }

    func testHandleACPRequestSurfacesPromptWhenAutoApproveDisabled() async {
        let handler = ACPPermissionHandler(autoApprove: false)
        let params = RequestPermissionParams(
            sessionId: "sess-1",
            toolCall: RequestPermissionToolCall(toolCallId: "tc-1", tool: "Bash", title: "Run ls"),
            options: [
                PermissionOption(optionId: "allow-once", name: "Allow once", kind: "allow_once"),
                PermissionOption(optionId: "reject-once", name: "Reject", kind: "reject_once"),
            ]
        )

        let task = Task {
            await handler.handleACPRequest(id: .int(7), params: params)
        }

        await waitUntil { handler.pendingPrompt != nil }
        XCTAssertEqual(handler.pendingPrompt?.toolTitle, "Run ls")

        handler.selectOption("allow-once")
        let result = await task.value

        XCTAssertEqual(
            result,
            RequestPermissionResult(outcome: .selected(optionId: "allow-once"))
        )
        XCTAssertNil(handler.pendingPrompt)
    }

    func testCancelPendingResumesCancelledOutcome() async {
        let handler = ACPPermissionHandler(autoApprove: false)
        let params = RequestPermissionParams(
            sessionId: "sess-1",
            toolCall: RequestPermissionToolCall(toolCallId: "tc-1", tool: "Bash", title: "Run ls"),
            options: [
                PermissionOption(optionId: "allow-once", name: "Allow once", kind: "allow_once"),
                PermissionOption(optionId: "reject-once", name: "Reject", kind: "reject_once"),
            ]
        )

        let task = Task {
            await handler.handleACPRequest(id: .int(11), params: params)
        }

        await waitUntil { handler.pendingPrompt != nil }
        handler.cancelPending()
        let result = await task.value

        XCTAssertEqual(result, RequestPermissionResult(outcome: .cancelled))
        XCTAssertNil(handler.pendingPrompt)
    }

    func testDenyPendingSelectsRejectOption() async {
        let handler = ACPPermissionHandler(autoApprove: false)
        let params = RequestPermissionParams(
            sessionId: "sess-1",
            toolCall: RequestPermissionToolCall(toolCallId: "tc-1", tool: "Read", title: "Read secrets"),
            options: [
                PermissionOption(optionId: "allow-once", name: "Allow once", kind: "allow_once"),
                PermissionOption(optionId: "reject-once", name: "Reject", kind: "reject_once"),
            ]
        )

        let task = Task {
            await handler.handleACPRequest(id: .int(9), params: params)
        }

        await waitUntil { handler.pendingPrompt != nil }
        handler.denyPending()
        let result = await task.value

        XCTAssertEqual(
            result,
            RequestPermissionResult(outcome: .selected(optionId: "reject-once"))
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 2,
        condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Condition not met before timeout")
    }
}
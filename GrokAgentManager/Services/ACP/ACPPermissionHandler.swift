import Foundation
import Observation

struct PermissionRequest: Equatable {
    let tool: String
    let description: String
}

enum PermissionOutcome: Equatable {
    case approved
    case denied
}

struct PendingPermissionPrompt: Identifiable, Equatable {
    let requestID: ACPJSONRPCID
    let sessionId: String
    let toolTitle: String
    let toolName: String
    let options: [PermissionOption]

    var id: String {
        switch requestID {
        case .int(let value):
            return "permission-\(value)"
        case .string(let value):
            return "permission-\(value)"
        }
    }
}

/// Responds to ACP `session/request_permission` when auto-approve is off; auto-selects allow when on.
@MainActor
@Observable
final class ACPPermissionHandler {
    var autoApprove: Bool
    var pendingPrompt: PendingPermissionPrompt?

    private var decisionContinuation: CheckedContinuation<RequestPermissionResult, Never>?

    init(autoApprove: Bool = true) {
        self.autoApprove = autoApprove
    }

    /// Legacy simple handler used by unit tests.
    func handle(_ request: PermissionRequest) async -> PermissionOutcome {
        autoApprove ? .approved : .denied
    }

    func handleACPRequest(id: ACPJSONRPCID, params: RequestPermissionParams) async -> RequestPermissionResult {
        if autoApprove {
            return RequestPermissionResult(outcome: autoAllowOutcome(from: params.options))
        }

        return await withCheckedContinuation { continuation in
            decisionContinuation = continuation
            pendingPrompt = PendingPermissionPrompt(
                requestID: id,
                sessionId: params.sessionId,
                toolTitle: params.toolCall.title ?? "Tool permission",
                toolName: params.toolCall.tool ?? "tool",
                options: params.options
            )
        }
    }

    func selectOption(_ optionId: String) {
        guard pendingPrompt != nil else { return }
        pendingPrompt = nil
        decisionContinuation?.resume(
            returning: RequestPermissionResult(outcome: .selected(optionId: optionId))
        )
        decisionContinuation = nil
    }

    func denyPending() {
        guard let prompt = pendingPrompt else { return }
        let rejectOption = prompt.options.first { $0.kind.hasPrefix("reject") }
            ?? prompt.options.last
        if let rejectOption {
            selectOption(rejectOption.optionId)
        } else {
            cancelPending()
        }
    }

    func cancelPending() {
        guard pendingPrompt != nil else { return }
        pendingPrompt = nil
        decisionContinuation?.resume(
            returning: RequestPermissionResult(outcome: .cancelled)
        )
        decisionContinuation = nil
    }

    // MARK: - Private

    private func autoAllowOutcome(from options: [PermissionOption]) -> RequestPermissionOutcome {
        if let allowOnce = options.first(where: { $0.kind == "allow_once" }) {
            return .selected(optionId: allowOnce.optionId)
        }
        if let allowAlways = options.first(where: { $0.kind == "allow_always" }) {
            return .selected(optionId: allowAlways.optionId)
        }
        if let firstAllow = options.first(where: { $0.kind.hasPrefix("allow") }) {
            return .selected(optionId: firstAllow.optionId)
        }
        if let first = options.first {
            return .selected(optionId: first.optionId)
        }
        return .cancelled
    }
}
import Foundation

struct PermissionRequest: Equatable {
    let tool: String
    let description: String
}

enum PermissionOutcome: Equatable {
    case approved
    case denied
}

/// Phase 6 stub: approve-all passthrough when auto-approve is on. Full permission RPC handling arrives in Phase 10.
struct ACPPermissionHandler {
    let autoApprove: Bool

    init(autoApprove: Bool = true) {
        self.autoApprove = autoApprove
    }

    func handle(_ request: PermissionRequest) async -> PermissionOutcome {
        autoApprove ? .approved : .denied
    }
}
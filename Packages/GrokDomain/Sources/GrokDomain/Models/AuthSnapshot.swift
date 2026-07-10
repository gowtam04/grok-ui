import Foundation

/// Runtime auth status snapshot (not long-term secrets).
public struct AuthSnapshot: Codable, Equatable, Sendable {
    public var status: AuthStatus
    public var detailMessage: String?
    public var checkedAt: Date
    public var usernameOrHint: String?

    public init(
        status: AuthStatus,
        detailMessage: String?,
        checkedAt: Date,
        usernameOrHint: String?
    ) {
        self.status = status
        self.detailMessage = detailMessage
        self.checkedAt = checkedAt
        self.usernameOrHint = usernameOrHint
    }
}

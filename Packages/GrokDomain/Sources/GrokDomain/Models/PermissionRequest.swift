import Foundation

/// Minimal permission prompt surfaced when auto-approve is off.
public struct PermissionRequest: Codable, Equatable, Sendable {
    public var id: String
    public var toolName: String
    public var detail: String

    public init(id: String, toolName: String, detail: String) {
        self.id = id
        self.toolName = toolName
        self.detail = detail
    }
}

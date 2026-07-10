import Foundation

/// A single message in a session transcript.
public struct Message: Codable, Equatable, Sendable {
    public var id: UUID
    public var role: MessageRole
    public var content: String
    public var createdAt: Date
    public var isStreaming: Bool

    public init(
        id: UUID,
        role: MessageRole,
        content: String,
        createdAt: Date,
        isStreaming: Bool
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.isStreaming = isStreaming
    }
}

import Foundation

/// Lightweight index row (matches `sessions/index.json` entries).
public struct SessionSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var cwd: String
    public var agentName: String?
    public var updatedAt: Date
    public var createdAt: Date

    public init(
        id: UUID,
        title: String,
        cwd: String,
        agentName: String?,
        updatedAt: Date,
        createdAt: Date
    ) {
        self.id = id
        self.title = title
        self.cwd = cwd
        self.agentName = agentName
        self.updatedAt = updatedAt
        self.createdAt = createdAt
    }
}

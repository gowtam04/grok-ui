import Foundation

/// A tool invocation recorded for the session panel / history.
public struct ToolCallRecord: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var status: ToolCallStatus
    public var argumentsSummary: String?
    public var resultSummary: String?
    public var isSubagent: Bool
    public var parentToolCallId: String?
    public var startedAt: Date?
    public var updatedAt: Date?
    public var durationMs: Int?

    public init(
        id: String,
        name: String,
        status: ToolCallStatus,
        argumentsSummary: String?,
        resultSummary: String?,
        isSubagent: Bool,
        parentToolCallId: String?,
        startedAt: Date?,
        updatedAt: Date?,
        durationMs: Int?
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.argumentsSummary = argumentsSummary
        self.resultSummary = resultSummary
        self.isSubagent = isSubagent
        self.parentToolCallId = parentToolCallId
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.durationMs = durationMs
    }
}

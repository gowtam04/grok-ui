import Foundation

/// Primary conversation unit (app-native).
public struct Session: Codable, Equatable, Sendable {
    public var id: UUID
    public var grokSessionId: String?
    public var title: String
    public var cwd: String
    public var agentName: String?
    public var model: String?
    public var transport: TransportKind
    public var status: SessionStatus
    public var messages: [Message]
    public var toolCalls: [ToolCallRecord]
    public var thoughtText: String
    public var plan: PlanSnapshot?
    public var createdAt: Date
    public var updatedAt: Date
    public var hasSentFirstPrompt: Bool

    public init(
        id: UUID,
        grokSessionId: String?,
        title: String,
        cwd: String,
        agentName: String?,
        model: String?,
        transport: TransportKind,
        status: SessionStatus,
        messages: [Message],
        toolCalls: [ToolCallRecord],
        thoughtText: String,
        plan: PlanSnapshot?,
        createdAt: Date,
        updatedAt: Date,
        hasSentFirstPrompt: Bool
    ) {
        self.id = id
        self.grokSessionId = grokSessionId
        self.title = title
        self.cwd = cwd
        self.agentName = agentName
        self.model = model
        self.transport = transport
        self.status = status
        self.messages = messages
        self.toolCalls = toolCalls
        self.thoughtText = thoughtText
        self.plan = plan
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.hasSentFirstPrompt = hasSentFirstPrompt
    }
}

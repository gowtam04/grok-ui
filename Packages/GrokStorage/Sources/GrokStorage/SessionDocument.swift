import Foundation
import GrokDomain

/// On-disk session envelope (`sessions/{id}.json`) with schema `version`.
///
/// Domain `Session` has no `version` field — version lives only on this envelope.
public struct SessionDocument: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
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
        version: Int = SessionDocument.currentVersion,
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
        self.version = version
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

    public init(session: Session, version: Int = SessionDocument.currentVersion) {
        self.version = version
        self.id = session.id
        self.grokSessionId = session.grokSessionId
        self.title = session.title
        self.cwd = session.cwd
        self.agentName = session.agentName
        self.model = session.model
        self.transport = session.transport
        self.status = session.status
        self.messages = session.messages
        self.toolCalls = session.toolCalls
        self.thoughtText = session.thoughtText
        self.plan = session.plan
        self.createdAt = session.createdAt
        self.updatedAt = session.updatedAt
        self.hasSentFirstPrompt = session.hasSentFirstPrompt
    }

    public func toSession() -> Session {
        Session(
            id: id,
            grokSessionId: grokSessionId,
            title: title,
            cwd: cwd,
            agentName: agentName,
            model: model,
            transport: transport,
            status: status,
            messages: messages,
            toolCalls: toolCalls,
            thoughtText: thoughtText,
            plan: plan,
            createdAt: createdAt,
            updatedAt: updatedAt,
            hasSentFirstPrompt: hasSentFirstPrompt
        )
    }

    public func toSummary() -> SessionSummary {
        SessionSummary(
            id: id,
            title: title,
            cwd: cwd,
            agentName: agentName,
            updatedAt: updatedAt,
            createdAt: createdAt
        )
    }
}

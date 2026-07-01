import Foundation
import SwiftData

@Model
final class ChatSession {
    @Attribute(.unique) var id: UUID
    var grokSessionId: String?
    var title: String
    var cwdPath: String
    var agentName: String?
    var modelId: String
    var runtimeState: SessionRuntimeState
    var isAgentLocked: Bool
    var lastError: String?
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \ChatMessage.session)
    var messages: [ChatMessage]

    @Relationship(deleteRule: .cascade, inverse: \ToolCallEvent.session)
    var toolEvents: [ToolCallEvent]

    @Relationship(deleteRule: .cascade, inverse: \PlanEntry.session)
    var planEntries: [PlanEntry]

    init(
        id: UUID = UUID(),
        cwdPath: String,
        modelId: String,
        agentName: String? = nil,
        title: String = "New Session",
        grokSessionId: String? = nil,
        runtimeState: SessionRuntimeState = .draft,
        isAgentLocked: Bool = false,
        lastError: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.cwdPath = cwdPath
        self.modelId = modelId
        self.agentName = agentName
        self.title = title
        self.grokSessionId = grokSessionId
        self.runtimeState = runtimeState
        self.isAgentLocked = isAgentLocked
        self.lastError = lastError
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = []
        self.toolEvents = []
        self.planEntries = []
    }

    func touchUpdatedAt() {
        updatedAt = Date()
    }

    var sortedMessages: [ChatMessage] {
        messages.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            if lhs.turnIndex != rhs.turnIndex {
                return lhs.turnIndex < rhs.turnIndex
            }
            switch (lhs.role, rhs.role) {
            case (.user, .assistant), (.user, .system), (.system, .assistant):
                return true
            case (.assistant, .user), (.system, .user), (.assistant, .system):
                return false
            default:
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }
}
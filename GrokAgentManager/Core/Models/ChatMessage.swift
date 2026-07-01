import Foundation
import SwiftData

@Model
final class ChatMessage {
    @Attribute(.unique) var id: UUID
    var role: MessageRole
    var content: String
    var isStreaming: Bool
    var createdAt: Date
    var turnIndex: Int
    var session: ChatSession?

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        session: ChatSession,
        isStreaming: Bool = false,
        turnIndex: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.session = session
        self.isStreaming = isStreaming
        self.turnIndex = turnIndex
        self.createdAt = createdAt
    }
}
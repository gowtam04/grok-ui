import Foundation

/// In-memory view-layer message used by `ChatViewModel` for streaming UI.
/// Persisted messages are stored as SwiftData `ChatMessage` entities.
struct ChatMessageItem: Equatable, Identifiable {
    let id: UUID
    let role: MessageRole
    var content: String
    var isStreaming: Bool

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        isStreaming: Bool = false
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.isStreaming = isStreaming
    }

    init(from message: ChatMessage) {
        self.id = message.id
        self.role = message.role
        self.content = message.content
        self.isStreaming = message.isStreaming
    }
}
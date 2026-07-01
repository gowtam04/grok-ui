import Foundation

struct ChatMessage: Equatable, Identifiable {
    let id: UUID
    let role: MessageRole
    var content: String
    var isStreaming: Bool
}
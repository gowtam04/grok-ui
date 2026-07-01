import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class SessionStore {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func createSession(
        cwdPath: String,
        modelId: String,
        agentName: String? = nil
    ) throws -> ChatSession {
        let session = ChatSession(
            cwdPath: cwdPath,
            modelId: modelId,
            agentName: agentName
        )
        modelContext.insert(session)
        return session
    }

    func fetchAll() throws -> [ChatSession] {
        var descriptor = FetchDescriptor<ChatSession>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor)
    }

    func fetch(id: UUID) throws -> ChatSession? {
        var descriptor = FetchDescriptor<ChatSession>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    func save() throws {
        try modelContext.save()
    }

    func delete(_ session: ChatSession) throws {
        modelContext.delete(session)
    }

    func appendMessage(
        to session: ChatSession,
        role: MessageRole,
        content: String,
        isStreaming: Bool = false
    ) throws -> ChatMessage {
        let turnIndex = nextTurnIndex(for: session, role: role)
        let message = ChatMessage(
            role: role,
            content: content,
            session: session,
            isStreaming: isStreaming,
            turnIndex: turnIndex
        )
        session.messages.append(message)
        session.touchUpdatedAt()
        return message
    }

    private func nextTurnIndex(for session: ChatSession, role: MessageRole) -> Int {
        let sortedMessages = session.sortedMessages

        if role == .user {
            if let lastTurn = sortedMessages.last?.turnIndex {
                return lastTurn + 1
            }
            return 0
        }

        if let lastUserTurn = sortedMessages.last(where: { $0.role == .user })?.turnIndex {
            return lastUserTurn
        }

        return sortedMessages.last?.turnIndex ?? 0
    }
}
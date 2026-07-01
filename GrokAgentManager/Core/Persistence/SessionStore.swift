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

    func deleteSessions(cwdPath: String) throws -> [ChatSession] {
        let normalizedPath = ProjectSessionGrouper.normalizePath(cwdPath)
        let matching = try fetchAll().filter {
            ProjectSessionGrouper.normalizePath($0.cwdPath) == normalizedPath
        }
        for session in matching {
            modelContext.delete(session)
        }
        return matching
    }

    func deleteMessage(_ message: ChatMessage, from session: ChatSession) {
        session.messages.removeAll { $0.id == message.id }
        modelContext.delete(message)
        session.touchUpdatedAt()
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

    func insertToolCall(
        to session: ChatSession,
        payload: ToolCallPayload,
        turnIndex: Int
    ) -> ToolCallEvent {
        let event = ToolCallEvent(
            session: session,
            toolName: payload.toolName,
            status: payload.status,
            turnIndex: turnIndex,
            grokToolCallId: payload.grokToolCallId,
            title: payload.title,
            inputSummary: payload.inputSummary,
            isSubagent: payload.isSubagent
        )
        session.toolEvents.append(event)
        session.touchUpdatedAt()
        return event
    }

    func applyToolCallUpdate(
        to session: ChatSession,
        payload: ToolCallUpdatePayload
    ) -> ToolCallEvent? {
        let event = resolveToolCallEvent(in: session, payload: payload)
        guard let event else { return nil }

        if let status = payload.status {
            event.status = status
            if status == .completed || status == .error {
                event.completedAt = Date()
            }
        }

        if let title = payload.title {
            event.title = title
        }

        if let outputSummary = payload.outputSummary {
            event.outputSummary = truncateSummary(outputSummary)
        }

        session.touchUpdatedAt()
        return event
    }

    func replacePlanEntries(
        for session: ChatSession,
        turnIndex: Int,
        items: [PlanPayload]
    ) -> [PlanEntry] {
        let staleEntries = session.planEntries.filter { $0.turnIndex == turnIndex }
        for entry in staleEntries {
            session.planEntries.removeAll { $0.id == entry.id }
            modelContext.delete(entry)
        }

        let entries = items.enumerated().map { index, item in
            PlanEntry(
                session: session,
                content: item.content,
                status: item.status,
                sortOrder: index,
                turnIndex: turnIndex
            )
        }

        session.planEntries.append(contentsOf: entries)
        session.touchUpdatedAt()
        return entries
    }

    private func resolveToolCallEvent(
        in session: ChatSession,
        payload: ToolCallUpdatePayload
    ) -> ToolCallEvent? {
        if let grokToolCallId = payload.grokToolCallId {
            return session.toolEvents.last { $0.grokToolCallId == grokToolCallId }
        }

        return session.toolEvents.last {
            $0.status == .pending || $0.status == .running
        }
    }

    private func truncateSummary(_ value: String, limit: Int = 480) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit)) + "…"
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
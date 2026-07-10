import Foundation
import GrokDomain
import GrokStorage

/// Sidebar session inventory: load, create, delete, rename, select.
@MainActor
@Observable
final class SessionListModel {
    private(set) var sessions: [SessionSummary] = []
    var selectedSessionId: UUID?
    var isLoading = false
    var loadError: String?

    private let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    var sortedSessions: [SessionSummary] {
        sessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    var isEmpty: Bool {
        sessions.isEmpty
    }

    // MARK: - Load

    func refresh() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            sessions = try await services.sessionStore.list()
        } catch {
            loadError = error.localizedDescription
            sessions = []
        }
    }

    // MARK: - Mutations

    @discardableResult
    func createSession(preselectedAgent: String? = nil) async -> Session {
        let settings = services.settings
        let now = Date()
        let session = Session(
            id: UUID(),
            grokSessionId: nil,
            title: "New Session",
            cwd: settings.defaultCwd,
            agentName: preselectedAgent ?? settings.defaultAgentName,
            model: settings.defaultModel,
            transport: settings.useAcpStdio ? .acp : .streamingJson,
            status: .draft,
            messages: [],
            toolCalls: [],
            thoughtText: "",
            plan: nil,
            createdAt: now,
            updatedAt: now,
            hasSentFirstPrompt: false
        )
        do {
            try await services.sessionStore.save(session)
            await refresh()
            selectedSessionId = session.id
        } catch {
            // Still return the in-memory session so chat can proceed; UI may toast via AppModel.
        }
        return session
    }

    func delete(id: UUID) async throws {
        try await services.sessionStore.delete(id: id)
        if selectedSessionId == id {
            selectedSessionId = nil
        }
        await refresh()
    }

    func rename(id: UUID, title: String) async throws {
        try await services.sessionStore.rename(id: id, title: title)
        await refresh()
    }

    func loadSession(id: UUID) async throws -> Session {
        try await services.sessionStore.load(id: id)
    }

    /// Upsert summary after chat save without full reload when possible.
    func noteSaved(_ session: Session) {
        let summary = SessionSummary(
            id: session.id,
            title: session.title,
            cwd: session.cwd,
            agentName: session.agentName,
            updatedAt: session.updatedAt,
            createdAt: session.createdAt
        )
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = summary
        } else {
            sessions.append(summary)
        }
        selectedSessionId = session.id
    }
}

import SwiftData
import SwiftUI

struct SessionListView: View {
    @Environment(AppState.self) private var appState
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(SessionStore.self) private var sessionStore
    @Environment(AgentStore.self) private var agentStore

    @Query(sort: \ChatSession.updatedAt, order: .reverse) private var sessions: [ChatSession]

    var body: some View {
        Group {
            if sessions.isEmpty {
                emptyState
            } else {
                sessionList
            }
        }
    }

    private var sessionList: some View {
        ForEach(sessions, id: \.id) { session in
            SessionRowView(
                session: session,
                isSelected: appState.selectedSessionID == session.id,
                isAgentMissing: isAgentMissing(session.agentName)
            )
            .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .onTapGesture {
                selectSession(session)
            }
        }
    }

    private var emptyState: some View {
        Text("No sessions yet")
            .font(AppTypography.callout())
            .foregroundStyle(AppColors.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
    }

    private func isAgentMissing(_ agentName: String?) -> Bool {
        guard let agentName, !agentName.isEmpty else { return false }
        return !agentStore.cachedAgents.contains { $0.name == agentName && $0.parseError == nil }
    }

    private func selectSession(_ session: ChatSession) {
        guard appState.selectedSessionID != session.id else { return }

        appState.selectedSidebarItem = .sessions
        appState.selectedSessionID = session.id

        Task {
            do {
                try await sessionCoordinator.selectSession(session)
            } catch {
                sessionCoordinator.activeSession?.lastError = error.localizedDescription
                try? sessionStore.save()
            }
        }
    }
}
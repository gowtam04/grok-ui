import SwiftData
import SwiftUI

struct SessionListView: View {
    @Environment(AppState.self) private var appState
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(SessionStore.self) private var sessionStore
    @Environment(AgentStore.self) private var agentStore
    @Environment(ChatViewModel.self) private var chatViewModel
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator

    @Query(sort: \ChatSession.updatedAt, order: .reverse) private var sessions: [ChatSession]

    @State private var sessionPendingRename: ChatSession?
    @State private var renameDraftTitle = ""
    @State private var sessionPendingDelete: ChatSession?

    var body: some View {
        Group {
            if sessions.isEmpty {
                emptyState
            } else {
                sessionList
            }
        }
        .alert(
            "Rename Session",
            isPresented: renameAlertBinding,
            presenting: sessionPendingRename
        ) { session in
            TextField("Title", text: $renameDraftTitle)
            Button("Save") {
                saveRename(for: session)
            }
            Button("Cancel", role: .cancel) {
                sessionPendingRename = nil
            }
        } message: { _ in
            Text("Enter a new title for this session.")
        }
        .alert(
            "Delete Session?",
            isPresented: deleteAlertBinding,
            presenting: sessionPendingDelete
        ) { session in
            Button("Delete", role: .destructive) {
                confirmDelete(session)
            }
            Button("Cancel", role: .cancel) {
                sessionPendingDelete = nil
            }
        } message: { session in
            Text("Remove \"\(session.title)\" from your local history? This cannot be undone.")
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
            .contextMenu {
                Button("Rename") {
                    beginRename(session)
                }

                Button("Delete", role: .destructive) {
                    sessionPendingDelete = session
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(AppColors.secondaryText.opacity(0.7))

            Text("No sessions yet")
                .font(AppTypography.callout())
                .fontWeight(.medium)
                .foregroundStyle(.primary)

            Text("Start a chat in your default project folder.")
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)

            Button {
                Task {
                    await runtimeCoordinator.createNewSession(
                        settingsStore: settingsStore,
                        appState: appState
                    )
                }
            } label: {
                Label("New Session", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColors.accent)
            .controlSize(.small)
            .disabled(!appState.grokFound)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(
            get: { sessionPendingRename != nil },
            set: { isPresented in
                if !isPresented {
                    sessionPendingRename = nil
                }
            }
        )
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { sessionPendingDelete != nil },
            set: { isPresented in
                if !isPresented {
                    sessionPendingDelete = nil
                }
            }
        )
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
                chatViewModel.showError(from: error)
                sessionCoordinator.activeSession?.lastError = error.localizedDescription
                try? sessionStore.save()
            }
        }
    }

    private func beginRename(_ session: ChatSession) {
        sessionPendingRename = session
        renameDraftTitle = session.title
    }

    private func saveRename(for session: ChatSession) {
        do {
            try sessionCoordinator.renameSession(session, title: renameDraftTitle)
            sessionPendingRename = nil
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func confirmDelete(_ session: ChatSession) {
        let wasSelected = appState.selectedSessionID == session.id

        do {
            try sessionCoordinator.deleteSession(session)
            if wasSelected {
                appState.selectedSessionID = nil
            }
            sessionPendingDelete = nil
        } catch {
            chatViewModel.showError(from: error)
        }
    }
}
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
    @Environment(\.sidebarIsHovered) private var sidebarIsHovered

    @Query(sort: \ChatSession.updatedAt, order: .reverse) private var sessions: [ChatSession]

    @State private var sessionPendingRename: ChatSession?
    @State private var renameDraftTitle = ""
    @State private var sessionPendingDelete: ChatSession?

    private var filteredSessions: [ChatSession] {
        ProjectSessionGrouper.filter(sessions, query: appState.sidebarSearchQuery)
    }

    private var projectGroups: [ProjectSessionGroup] {
        let groups = ProjectSessionGrouper.group(
            filteredSessions,
            pinnedPaths: settingsStore.settings.pinnedProjectPaths
        )
        let trimmed = appState.sidebarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return groups }

        let needle = trimmed.lowercased()
        return groups.filter { group in
            !group.sessions.isEmpty
                || group.projectName.lowercased().contains(needle)
                || group.cwdPath.lowercased().contains(needle)
        }
    }

    var body: some View {
        Group {
            if sessions.isEmpty && settingsStore.settings.pinnedProjectPaths.isEmpty {
                emptyState
            } else if projectGroups.isEmpty {
                noSearchResults
            } else {
                projectGroupList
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
        .onAppear {
            ensureProjectsExpanded()
        }
        .onChange(of: filteredSessions.count) { _, _ in
            ensureProjectsExpanded()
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

    private var projectGroupList: some View {
        ForEach(projectGroups) { group in
            DisclosureGroup(
                isExpanded: expandedBinding(for: group.id)
            ) {
                ForEach(group.sessions, id: \.id) { session in
                    SessionRowView(
                        session: session,
                        isSelected: appState.selectedSessionID == session.id,
                        isAgentMissing: isAgentMissing(session.agentName)
                    )
                    .listRowInsets(EdgeInsets(top: 1, leading: 16, bottom: 1, trailing: 8))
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
            } label: {
                HStack(spacing: 6) {
                    Text(group.projectName)
                        .font(AppTypography.callout())
                        .fontWeight(.medium)

                    if !group.sessions.isEmpty {
                        Text("\(group.sessions.count)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(AppColors.secondaryText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(AppColors.separator.opacity(0.4))
                            .clipShape(Capsule())
                    }

                    Spacer(minLength: 0)

                    SidebarHoverPlusButton(
                        isVisible: sidebarIsHovered,
                        isEnabled: appState.grokFound,
                        help: "New session in \(group.projectName)"
                    ) {
                        Task {
                            await createNewSession(in: group.cwdPath)
                        }
                    }
                }
            }
            .listRowBackground(Color.clear)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No sessions yet")
                .font(AppTypography.callout())
                .fontWeight(.medium)
                .foregroundStyle(.primary)

            Text("Use New Chat above, or hover Projects and tap + to add a folder.")
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
    }

    private var noSearchResults: some View {
        Text("No matching sessions")
            .font(AppTypography.caption())
            .foregroundStyle(AppColors.secondaryText)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
    }

    private func expandedBinding(for projectID: String) -> Binding<Bool> {
        Binding(
            get: { appState.expandedProjectPaths.contains(projectID) },
            set: { isExpanded in
                if isExpanded {
                    appState.expandedProjectPaths.insert(projectID)
                } else {
                    appState.expandedProjectPaths.remove(projectID)
                }
            }
        )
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

    private func ensureProjectsExpanded() {
        for group in projectGroups {
            appState.expandedProjectPaths.insert(group.id)
        }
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

    private func createNewSession(in cwdPath: String) async {
        let cwdURL = URL(fileURLWithPath: cwdPath, isDirectory: true)
        await runtimeCoordinator.createNewSession(
            cwd: cwdURL,
            settingsStore: settingsStore,
            appState: appState
        )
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
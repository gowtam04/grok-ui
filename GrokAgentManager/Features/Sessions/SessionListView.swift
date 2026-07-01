import SwiftData
import SwiftUI

private struct PendingSessionDeletion: Identifiable {
    let id: UUID
    let title: String
}

private struct PendingProjectDeletion: Identifiable {
    let id: String
    let projectName: String
    let cwdPath: String
    let sessionCount: Int
}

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
    @State private var pendingSessionDeletion: PendingSessionDeletion?
    @State private var pendingProjectDeletion: PendingProjectDeletion?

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
        sessionListContent
            .modifier(RenameSessionAlertModifier(
                sessionPendingRename: $sessionPendingRename,
                renameDraftTitle: $renameDraftTitle,
                onSave: saveRename
            ))
            .modifier(DeleteSessionAlertModifier(
                pendingSessionDeletion: $pendingSessionDeletion,
                onConfirm: confirmDelete
            ))
            .modifier(DeleteProjectAlertModifier(
                pendingProjectDeletion: $pendingProjectDeletion,
                message: deleteProjectMessage,
                onConfirm: confirmDeleteProject
            ))
            .onAppear {
                ensureProjectsExpanded()
            }
            .onChange(of: filteredSessions.count) { _, _ in
                ensureProjectsExpanded()
            }
    }

    @ViewBuilder
    private var sessionListContent: some View {
        if sessions.isEmpty && settingsStore.settings.pinnedProjectPaths.isEmpty {
            emptyState
        } else if projectGroups.isEmpty {
            noSearchResults
        } else {
            projectGroupList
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

                        Button("Delete") {
                            pendingSessionDeletion = PendingSessionDeletion(
                                id: session.id,
                                title: session.title
                            )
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
                .contextMenu {
                    Button("Delete Project", role: .destructive) {
                        pendingProjectDeletion = PendingProjectDeletion(
                            id: group.id,
                            projectName: group.projectName,
                            cwdPath: group.cwdPath,
                            sessionCount: group.sessions.count
                        )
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

    private func confirmDelete(sessionID: UUID) {
        let wasSelected = appState.selectedSessionID == sessionID
        pendingSessionDeletion = nil

        guard let session = sessions.first(where: { $0.id == sessionID }) else { return }

        do {
            try sessionCoordinator.deleteSession(session)
            if wasSelected {
                appState.selectedSessionID = nil
            }
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func deleteProjectMessage(for request: PendingProjectDeletion) -> String {
        if request.sessionCount == 0 {
            return "Remove \"\(request.projectName)\" from your projects?"
        }

        let sessionLabel = request.sessionCount == 1 ? "1 session" : "\(request.sessionCount) sessions"
        return """
        Delete "\(request.projectName)" and all \(sessionLabel)? \
        This removes local chat history only and cannot be undone.
        """
    }

    private func confirmDeleteProject(_ request: PendingProjectDeletion) {
        let normalizedPath = ProjectSessionGrouper.normalizePath(request.cwdPath)
        let wasSelectedInProject = sessions.contains { session in
            session.id == appState.selectedSessionID
                && ProjectSessionGrouper.normalizePath(session.cwdPath) == normalizedPath
        }
        pendingProjectDeletion = nil

        do {
            try sessionCoordinator.deleteProject(cwdPath: request.cwdPath)
            settingsStore.settings.pinnedProjectPaths.removeAll {
                ProjectSessionGrouper.normalizePath($0) == normalizedPath
            }
            settingsStore.save()

            appState.expandedProjectPaths.remove(request.id)

            if wasSelectedInProject {
                appState.selectedSessionID = nil
            }
        } catch {
            chatViewModel.showError(from: error)
        }
    }
}

private struct RenameSessionAlertModifier: ViewModifier {
    @Binding var sessionPendingRename: ChatSession?
    @Binding var renameDraftTitle: String
    let onSave: (ChatSession) -> Void

    private var isPresented: Binding<Bool> {
        Binding(
            get: { sessionPendingRename != nil },
            set: { isPresented in
                if !isPresented {
                    sessionPendingRename = nil
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content.alert(
            "Rename Session",
            isPresented: isPresented,
            presenting: sessionPendingRename
        ) { session in
            TextField("Title", text: $renameDraftTitle)
            Button("Save") {
                onSave(session)
            }
            Button("Cancel", role: .cancel) {
                sessionPendingRename = nil
            }
        } message: { _ in
            Text("Enter a new title for this session.")
        }
    }
}

private struct DeleteSessionAlertModifier: ViewModifier {
    @Binding var pendingSessionDeletion: PendingSessionDeletion?

    private var isPresented: Binding<Bool> {
        Binding(
            get: { pendingSessionDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    pendingSessionDeletion = nil
                }
            }
        )
    }

    let onConfirm: (UUID) -> Void

    func body(content: Content) -> some View {
        content.alert(
            "Delete Session?",
            isPresented: isPresented,
            presenting: pendingSessionDeletion
        ) { request in
            Button("Delete", role: .destructive) {
                onConfirm(request.id)
            }
            Button("Cancel", role: .cancel) {
                pendingSessionDeletion = nil
            }
        } message: { request in
            Text("Remove \"\(request.title)\" from your local history? This cannot be undone.")
        }
    }
}

private struct DeleteProjectAlertModifier: ViewModifier {
    @Binding var pendingProjectDeletion: PendingProjectDeletion?

    private var isPresented: Binding<Bool> {
        Binding(
            get: { pendingProjectDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    pendingProjectDeletion = nil
                }
            }
        )
    }

    let message: (PendingProjectDeletion) -> String
    let onConfirm: (PendingProjectDeletion) -> Void

    func body(content: Content) -> some View {
        content.alert(
            "Delete Project?",
            isPresented: isPresented,
            presenting: pendingProjectDeletion
        ) { request in
            Button("Delete", role: .destructive) {
                onConfirm(request)
            }
            Button("Cancel", role: .cancel) {
                pendingProjectDeletion = nil
            }
        } message: { request in
            Text(message(request))
        }
    }
}
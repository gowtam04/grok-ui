import AppKit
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
    @Environment(SessionStore.self) private var sessionStore
    @Environment(AgentStore.self) private var agentStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator
    @Environment(\.sidebarIsHovered) private var sidebarIsHovered

    private var sessionCoordinator: SessionCoordinator {
        runtimeCoordinator.sessionDependencies.sessionCoordinator
    }

    private var chatViewModel: ChatViewModel {
        runtimeCoordinator.sessionDependencies.chatViewModel
    }

    @Query(sort: \ChatSession.updatedAt, order: .reverse) private var sessions: [ChatSession]

    @State private var sessionPendingRename: ChatSession?
    @State private var renameDraftTitle = ""
    @State private var pendingSessionDeletion: PendingSessionDeletion?
    @State private var pendingProjectDeletion: PendingProjectDeletion?

    private var filteredSessions: [ChatSession] {
        ProjectSessionGrouper.filter(sessions, query: appState.sidebarSearchQuery)
    }

    private var sidebarLayout: SessionSidebarLayout {
        let layout = ProjectSessionGrouper.layout(
            filteredSessions,
            pinnedPaths: settingsStore.settings.pinnedProjectPaths,
            chatsCwdPath: settingsStore.settings.defaultCwd
        )
        let trimmed = appState.sidebarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return layout }

        let needle = trimmed.lowercased()
        let filteredProjects = layout.projects.filter { group in
            !group.sessions.isEmpty
                || group.projectName.lowercased().contains(needle)
                || group.cwdPath.lowercased().contains(needle)
        }

        let chatsMatchesQuery = layout.chats.projectName.lowercased().contains(needle)
            || layout.chats.cwdPath.lowercased().contains(needle)
        let filteredChatSessions = chatsMatchesQuery
            ? layout.chats.sessions
            : layout.chats.sessions.filter { session in
                session.title.lowercased().contains(needle)
                    || (session.agentName?.lowercased().contains(needle) ?? false)
            }
        let filteredChats = ProjectSessionGroup(
            id: layout.chats.id,
            projectName: layout.chats.projectName,
            cwdPath: layout.chats.cwdPath,
            sessions: filteredChatSessions,
            isChats: true
        )

        return SessionSidebarLayout(projects: filteredProjects, chats: filteredChats)
    }

    var body: some View {
        Group {
            projectsSection
            chatsSection
        }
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
            ensureGroupsExpanded()
        }
        .onChange(of: filteredSessions.count) { _, _ in
            ensureGroupsExpanded()
        }
    }

    private var projectsSection: some View {
        Section {
            if sessions.isEmpty && settingsStore.settings.pinnedProjectPaths.isEmpty {
                emptyState
            } else if sidebarLayout.projects.isEmpty && hasActiveSearch {
                noSearchResults
            } else if sidebarLayout.projects.isEmpty {
                noProjectsState
            } else {
                ForEach(sidebarLayout.projects) { group in
                    projectGroupRow(group)
                }
            }
        } header: {
            projectsSectionHeader
        }
    }

    private var chatsSection: some View {
        Section {
            ForEach(sidebarLayout.chats.sessions, id: \.id) { session in
                SessionRowView(
                    session: session,
                    isSelected: appState.selectedSessionID == session.id,
                    isAgentMissing: isAgentMissing(session.agentName),
                    showsProjectBadge: false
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
        } header: {
            chatsSectionHeader
        }
    }

    private var chatsSectionHeader: some View {
        HStack(spacing: 4) {
            Text(ProjectSessionGrouper.chatsDisplayName)
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)

            if !sidebarLayout.chats.sessions.isEmpty {
                Text("\(sidebarLayout.chats.sessions.count)")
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
                help: "New chat"
            ) {
                Task {
                    await createNewSession(in: sidebarLayout.chats.cwdPath)
                }
            }
        }
    }

    private var projectsSectionHeader: some View {
        HStack(spacing: 4) {
            Text("Projects")
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)

            Spacer(minLength: 0)

            SidebarHoverPlusButton(
                isVisible: sidebarIsHovered,
                isEnabled: appState.grokFound,
                help: "Add project folder"
            ) {
                addProjectFolder()
            }
        }
    }

    private var hasActiveSearch: Bool {
        !appState.sidebarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private func projectGroupRow(_ group: ProjectSessionGroup) -> some View {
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
                    help: group.isChats ? "New chat" : "New session in \(group.projectName)"
                ) {
                    Task {
                        await createNewSession(in: group.cwdPath)
                    }
                }
            }
            .contextMenu {
                if !group.isChats {
                    Button("Delete Project") {
                        pendingProjectDeletion = PendingProjectDeletion(
                            id: group.id,
                            projectName: group.projectName,
                            cwdPath: group.cwdPath,
                            sessionCount: group.sessions.count
                        )
                    }
                }
            }
        }
        .listRowBackground(Color.clear)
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

    private var noProjectsState: some View {
        Text("No projects yet")
            .font(AppTypography.caption())
            .foregroundStyle(AppColors.secondaryText)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
    }

    private var noSearchResults: some View {
        Text("No matching sessions")
            .font(AppTypography.caption())
            .foregroundStyle(AppColors.secondaryText)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
    }

    private func expandedBinding(for groupID: String) -> Binding<Bool> {
        Binding(
            get: { appState.expandedProjectPaths.contains(groupID) },
            set: { isExpanded in
                if isExpanded {
                    appState.expandedProjectPaths.insert(groupID)
                } else {
                    appState.expandedProjectPaths.remove(groupID)
                }
            }
        )
    }

    private func ensureGroupsExpanded() {
        for group in sidebarLayout.projects {
            appState.expandedProjectPaths.insert(group.id)
        }
    }

    private func isAgentMissing(_ agentName: String?) -> Bool {
        guard let agentName, !agentName.isEmpty else { return false }
        return !agentStore.cachedAgents.contains { $0.name == agentName && $0.parseError == nil }
    }

    private func selectSession(_ session: ChatSession) {
        let isSameSession = appState.selectedSessionID == session.id
        let hasVisibleMessages = !chatViewModel.messages.isEmpty
            && sessionCoordinator.activeSession?.id == session.id
        let needsTransportReattach = isSameSession
            && sessionCoordinator.activeSession?.id == session.id
            && !sessionCoordinator.isTransportAttached
        guard !isSameSession || !hasVisibleMessages || needsTransportReattach else { return }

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

    private func addProjectFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add Project Folder"
        panel.message = "Choose a folder to add to your project list."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.treatsFilePackagesAsDirectories = false

        let defaultPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects", isDirectory: true)
        panel.directoryURL = defaultPath

        guard panel.runModal() == .OK, let url = panel.url else { return }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return
        }

        let normalizedPath = ProjectSessionGrouper.normalizePath(url.path)
        let chatsPath = ProjectSessionGrouper.normalizePath(settingsStore.settings.defaultCwd)
        guard normalizedPath != chatsPath else { return }

        let existingPaths = settingsStore.settings.pinnedProjectPaths.map(ProjectSessionGrouper.normalizePath)
        guard !existingPaths.contains(normalizedPath) else {
            appState.expandedProjectPaths.insert(normalizedPath)
            return
        }

        settingsStore.settings.pinnedProjectPaths.insert(normalizedPath, at: 0)
        settingsStore.save()
        appState.expandedProjectPaths.insert(normalizedPath)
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

    let message: (PendingProjectDeletion) -> String
    let onConfirm: (PendingProjectDeletion) -> Void

    func body(content: Content) -> some View {
        content.alert(
            "Delete Project?",
            isPresented: isPresented,
            actions: {
                Button("Delete", role: .destructive) {
                    guard let request = pendingProjectDeletion else { return }
                    pendingProjectDeletion = nil
                    Task { @MainActor in
                        onConfirm(request)
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingProjectDeletion = nil
                }
            },
            message: {
                if let request = pendingProjectDeletion {
                    Text(message(request))
                }
            }
        )
    }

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
}
import SwiftUI

struct ChatView: View {
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator

    var body: some View {
        ChatViewContent(dependencies: runtimeCoordinator.sessionDependencies)
    }
}

private struct ChatViewContent: View {
    @Bindable var dependencies: SessionDependencies

    @Environment(AppState.self) private var appState
    @Environment(SessionStore.self) private var sessionStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AgentStore.self) private var agentStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator
    @Environment(\.grokAuthService) private var authService

    @State private var availableAgents: [AgentProfile] = []
    @State private var availableModels: [String] = []
    @State private var gitBranch: String?
    @State private var isSigningIn = false
    @State private var autoApproveBinding = true

    private var chatViewModel: ChatViewModel {
        dependencies.chatViewModel
    }

    private var sessionCoordinator: SessionCoordinator {
        dependencies.sessionCoordinator
    }

    private var permissionHandler: ACPPermissionHandler {
        dependencies.permissionHandler
    }

    var body: some View {
        @Bindable var chatViewModel = dependencies.chatViewModel

        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                blockingBannerSection

                MessageListView(
                    messages: chatViewModel.messages,
                    isStreaming: chatViewModel.isStreaming,
                    streamRevision: chatViewModel.streamRevision,
                    projectName: emptyStateProjectName
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ChatComposerView(
                    text: $chatViewModel.inputText,
                    autoApprove: $autoApproveBinding,
                    canSend: chatViewModel.canSend,
                    isInputDisabled: chatViewModel.isStreaming || isAuthBlocking,
                    models: availableModels,
                    selectedModel: sessionModelLabel,
                    isModelDisabled: !appState.grokFound || sessionCoordinator.isModelLocked,
                    cwd: chatViewModel.cwd,
                    agents: availableAgents,
                    selectedAgentName: sessionCoordinator.selectedAgentName,
                    isFolderDisabled: !appState.grokFound || !chatViewModel.messages.isEmpty,
                    isAgentDisabled: !appState.grokFound
                        || sessionCoordinator.activeSession?.isAgentLocked == true,
                    gitBranch: gitBranch,
                    onSend: {
                        Task { await sendMessage() }
                    },
                    onModelSelect: { model in
                        handleModelSelected(model)
                    },
                    onFolderSelect: { url in
                        Task { await handleFolderSelected(url) }
                    },
                    onAgentSelect: { agentName in
                        handleAgentSelected(agentName)
                    }
                )
            }

            toastOverlay
        }
        .background(AppColors.canvasBackground)
        .overlay {
            if let prompt = permissionHandler.pendingPrompt {
                ZStack {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()

                    PermissionPromptView(
                        prompt: prompt,
                        onSelect: { optionId in
                            permissionHandler.selectOption(optionId)
                        },
                        onDeny: {
                            permissionHandler.denyPending()
                        }
                    )
                }
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: permissionHandler.pendingPrompt != nil)
        .task(id: agentRefreshKey) {
            await loadAgents()
        }
        .task(id: modelRefreshKey) {
            await loadModels()
        }
        .task(id: gitRefreshKey) {
            await loadGitBranch()
        }
        .onAppear {
            syncAuthStateToViewModel()
            autoApproveBinding = permissionHandler.autoApprove
        }
        .task(id: sessionLoadKey) {
            await loadSelectedSessionIfNeeded()
        }
        .onChange(of: appState.authState) { _, _ in
            syncAuthStateToViewModel()
        }
        .onChange(of: autoApproveBinding) { _, newValue in
            permissionHandler.autoApprove = newValue
            settingsStore.settings.autoApprove = newValue
            settingsStore.save()
            runtimeCoordinator.sessionDependencies.syncSettings(settingsStore.settings)
        }
        .onChange(of: permissionHandler.autoApprove) { _, newValue in
            autoApproveBinding = newValue
        }
    }

    private var isAuthBlocking: Bool {
        switch appState.authState {
        case .authenticated:
            return false
        case .checking:
            return true
        default:
            return true
        }
    }

    private var agentRefreshKey: String {
        [
            appState.grokFound.description,
            settingsStore.settings.defaultCwd,
            agentStore.lastSuccessfulFetch?.timeIntervalSince1970.description ?? "none",
        ].joined(separator: "|")
    }

    private var modelRefreshKey: String {
        [
            appState.grokFound.description,
            appState.resolvedGrokPath?.path ?? "none",
        ].joined(separator: "|")
    }

    private var gitRefreshKey: String {
        chatViewModel.cwd?.path ?? "none"
    }

    private var sessionLoadKey: String {
        [
            appState.selectedSessionID?.uuidString ?? "none",
            String(runtimeCoordinator.sessionEpoch),
        ].joined(separator: "|")
    }

    private var emptyStateProjectName: String? {
        guard let cwd = chatViewModel.cwd else { return nil }
        let normalizedCwd = ProjectSessionGrouper.normalizePath(cwd.path)
        let normalizedDefault = ProjectSessionGrouper.normalizePath(settingsStore.settings.defaultCwd)
        guard normalizedCwd != normalizedDefault else { return nil }
        return cwd.lastPathComponent
    }

    // MARK: - Banners

    @ViewBuilder
    private var blockingBannerSection: some View {
        if !appState.grokFound {
            StatusBanner.grokNotFound {
                appState.selectedSidebarItem = .settings
            }
        } else if case .checking = appState.authState {
            StatusBanner(
                icon: "arrow.triangle.2.circlepath",
                iconColor: AppColors.accent,
                title: "Checking authentication",
                message: "Verifying your Grok sign-in status…",
                backgroundColor: AppColors.accent.opacity(0.08)
            )
        } else if case .notAuthenticated = appState.authState {
            StatusBanner.notAuthenticated {
                Task { await signInFromBanner() }
            }
        } else if case .error(let message) = appState.authState {
            StatusBanner(
                icon: "exclamationmark.triangle.fill",
                iconColor: .red,
                title: "Authentication error",
                message: message,
                backgroundColor: Color.red.opacity(0.08),
                actionTitle: "Sign In",
                action: {
                    Task { await signInFromBanner() }
                }
            )
        } else if isSelectedAgentMissing {
            StatusBanner(
                icon: "exclamationmark.triangle.fill",
                iconColor: .orange,
                title: "Agent not found",
                message: missingAgentBannerMessage
            )
        }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let toast = chatViewModel.toastBanner {
            VStack {
                Spacer()

                ErrorToastView(
                    title: chatViewModel.toastTitle,
                    message: chatViewModel.toastMessage,
                    retryTitle: toastRetryTitle(for: toast),
                    onRetry: toastRetryAction(for: toast),
                    onDismiss: {
                        chatViewModel.dismissToast()
                    }
                )
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            .padding(.horizontal, 20)
            .animation(.easeInOut(duration: 0.2), value: chatViewModel.toastBanner != nil)
        }
    }

    private var isSelectedAgentMissing: Bool {
        guard let agentName = sessionCoordinator.selectedAgentName, !agentName.isEmpty else {
            return false
        }
        return !availableAgents.contains { $0.name == agentName && $0.parseError == nil }
    }

    private var missingAgentBannerMessage: String {
        let agentName = sessionCoordinator.selectedAgentName ?? "Unknown"
        return "\"\(agentName)\" is no longer available. New sessions will need a different agent."
    }

    private var sessionModelLabel: String {
        if let agentName = sessionCoordinator.selectedAgentName,
           let agentModel = availableAgents.first(where: { $0.name == agentName })?.model {
            return agentModel
        }
        return sessionCoordinator.activeSession?.modelId ?? settingsStore.settings.defaultModel
    }

    // MARK: - Actions

    private func loadAgents() async {
        guard appState.grokFound else {
            availableAgents = []
            return
        }

        let cwdPath = settingsStore.settings.defaultCwd
        var isDirectory: ObjCBool = false
        let cwd: URL?
        if FileManager.default.fileExists(atPath: cwdPath, isDirectory: &isDirectory),
           isDirectory.boolValue {
            cwd = URL(fileURLWithPath: cwdPath, isDirectory: true)
        } else {
            cwd = nil
        }

        let result = await agentStore.listAgentsUsingCacheOnFailure(cwd: cwd)
        availableAgents = result.agents.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func loadModels() async {
        guard appState.grokFound, let grokURL = appState.resolvedGrokPath else {
            availableModels = []
            return
        }

        let service = GrokModelsService(grokURL: grokURL)
        do {
            availableModels = try await service.fetchModels()
        } catch {
            availableModels = [settingsStore.settings.defaultModel]
        }
    }

    private func loadGitBranch() async {
        guard let cwd = chatViewModel.cwd else {
            gitBranch = nil
            return
        }
        gitBranch = await GitBranchService.currentBranch(cwd: cwd)
    }

    private func handleFolderSelected(_ url: URL) async {
        guard appState.grokFound else { return }

        do {
            try await sessionCoordinator.createNewSession(
                cwd: url,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
            appState.selectedSessionID = sessionCoordinator.activeSession?.id
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func handleAgentSelected(_ agentName: String?) {
        if let agentName,
           !availableAgents.contains(where: { $0.name == agentName && $0.parseError == nil }) {
            chatViewModel.showError(
                from: SessionCoordinatorError.agentNotFound(name: agentName)
            )
            return
        }

        do {
            try sessionCoordinator.updateAgentSelection(agentName)
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func handleModelSelected(_ model: String) {
        settingsStore.settings.defaultModel = model
        settingsStore.save()

        do {
            try sessionCoordinator.updateModelSelection(model)
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func toastRetryTitle(for toast: ChatBanner) -> String? {
        switch toast {
        case .resumeFailed:
            return "Start Fresh"
        case .connectionLost:
            return "Restart Session"
        default:
            return nil
        }
    }

    private func toastRetryAction(for toast: ChatBanner) -> (() -> Void)? {
        switch toast {
        case .resumeFailed:
            return { Task { await startFreshSession() } }
        case .connectionLost:
            return { Task { await restartSession() } }
        default:
            return nil
        }
    }

    private func syncAuthStateToViewModel() {
        runtimeCoordinator.mirrorAuthState(appState.authState, appState: appState)
    }

    private func signInFromBanner() async {
        guard !isSigningIn else { return }
        isSigningIn = true
        runtimeCoordinator.mirrorAuthState(.checking, appState: appState)
        defer { isSigningIn = false }

        do {
            try await authService.login()
            await runtimeCoordinator.runAuthCheck(authService: authService, appState: appState)
        } catch let error as GrokAuthServiceError {
            switch error {
            case .grokNotConfigured:
                runtimeCoordinator.mirrorAuthState(
                    .error("Grok CLI is not configured."),
                    appState: appState
                )
            case .loginFailed(let message):
                runtimeCoordinator.mirrorAuthState(.error(message), appState: appState)
            case .logoutFailed:
                runtimeCoordinator.mirrorAuthState(.notAuthenticated, appState: appState)
            }
        } catch {
            runtimeCoordinator.mirrorAuthState(.error(error.localizedDescription), appState: appState)
        }
    }

    private func sendMessage() async {
        guard chatViewModel.canSend else { return }

        let text = chatViewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        do {
            try await sessionCoordinator.sendMessage(text)
        } catch {
            chatViewModel.showError(from: error)
            reloadMessagesFromActiveSession()
            chatViewModel.inputText = text
        }
    }

    private func loadSelectedSessionIfNeeded() async {
        guard let sessionID = appState.selectedSessionID else { return }

        do {
            try await sessionCoordinator.ensureSessionLoaded(sessionID: sessionID)
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func reloadMessagesFromActiveSession() {
        if let sessionID = sessionCoordinator.activeSession?.id ?? appState.selectedSessionID,
           let session = try? sessionStore.fetch(id: sessionID),
           !session.sortedMessages.isEmpty {
            chatViewModel.loadMessages(from: session.sortedMessages)
            return
        }

        guard let session = sessionCoordinator.activeSession,
              !session.sortedMessages.isEmpty else {
            return
        }
        chatViewModel.loadMessages(from: session.sortedMessages)
    }

    private func startFreshSession() async {
        do {
            try await sessionCoordinator.startFreshSession()
            chatViewModel.dismissToast()
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func restartSession() async {
        do {
            try await sessionCoordinator.reconnectSession()
            chatViewModel.dismissToast()
        } catch {
            chatViewModel.showError(from: error)
        }
    }
}
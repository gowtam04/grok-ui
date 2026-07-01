import SwiftUI

struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Environment(ChatViewModel.self) private var chatViewModel
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AgentStore.self) private var agentStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator
    @Environment(ACPPermissionHandler.self) private var permissionHandler
    @Environment(\.grokAuthService) private var authService

    @State private var availableAgents: [AgentProfile] = []
    @State private var isSigningIn = false

    var body: some View {
        @Bindable var chatViewModel = chatViewModel

        VStack(spacing: 0) {
            bannerSection

            header

            Divider()
                .overlay(AppColors.separator)

            MessageListView(
                messages: chatViewModel.messages,
                isStreaming: chatViewModel.isStreaming
            )

            Divider()
                .overlay(AppColors.separator)

            ChatInputView(
                text: $chatViewModel.inputText,
                canSend: chatViewModel.canSend,
                isInputDisabled: chatViewModel.isStreaming || isAuthBlocking,
                onSend: {
                    Task { await sendMessage() }
                }
            )
        }
        .background(AppColors.background)
        .task(id: agentRefreshKey) {
            await loadAgents()
        }
        .onAppear {
            syncAuthStateToViewModel()
        }
        .onChange(of: appState.authState) { _, _ in
            syncAuthStateToViewModel()
        }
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

    // MARK: - Banners

    @ViewBuilder
    private var bannerSection: some View {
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
        } else if case .resumeFailed(let message) = chatViewModel.banner {
            StatusBanner.resumeFailed(message: message) {
                Task { await startFreshSession() }
            }
        } else if isSelectedAgentMissing {
            StatusBanner(
                icon: "exclamationmark.triangle.fill",
                iconColor: .orange,
                title: "Agent not found",
                message: missingAgentBannerMessage
            )
        } else if case .connectionLost(let message) = chatViewModel.banner {
            StatusBanner.connectionLost(message: message) {
                Task { await restartSession() }
            }
        } else if case .error(let message) = chatViewModel.banner {
            StatusBanner.error(message)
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

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            FolderPickerField(path: chatViewModel.cwd) { url in
                Task { await handleFolderSelected(url) }
            }
            .disabled(!appState.grokFound || !chatViewModel.messages.isEmpty)

            AgentPicker(
                agents: availableAgents,
                selectedAgentName: sessionCoordinator.selectedAgentName,
                isDisabled: !appState.grokFound || sessionCoordinator.activeSession?.isAgentLocked == true,
                onSelect: { agentName in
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
            )

            Spacer()

            Label(sessionModelLabel, systemImage: "cpu")
                .font(AppTypography.mono(12))
                .foregroundStyle(AppColors.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(AppColors.cardBackground)
                .clipShape(Capsule())
                .overlay {
                    Capsule()
                        .stroke(AppColors.separator, lineWidth: 1)
                }
                .help("Model: \(sessionModelLabel)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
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
            chatViewModel.abortPendingSend(restoreText: text)
        }
    }

    private func startFreshSession() async {
        do {
            try await sessionCoordinator.startFreshSession()
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func restartSession() async {
        do {
            try await sessionCoordinator.reconnectSession()
        } catch {
            chatViewModel.showError(from: error)
        }
    }
}
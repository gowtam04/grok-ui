import SwiftUI

struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Environment(ChatViewModel.self) private var chatViewModel
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AgentStore.self) private var agentStore

    @State private var availableAgents: [AgentProfile] = []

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
                isInputDisabled: chatViewModel.isStreaming,
                onSend: {
                    Task { await sendMessage() }
                }
            )
        }
        .background(AppColors.background)
        .task(id: agentRefreshKey) {
            await loadAgents()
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
        } else if isSelectedAgentMissing {
            StatusBanner(
                icon: "exclamationmark.triangle.fill",
                iconColor: .orange,
                title: "Agent not found",
                message: missingAgentBannerMessage
            )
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
}
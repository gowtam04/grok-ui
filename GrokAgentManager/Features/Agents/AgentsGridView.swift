import SwiftUI

struct AgentsGridView: View {
    @Environment(AppState.self) private var appState
    @Environment(AgentStore.self) private var agentStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator

    private var sessionCoordinator: SessionCoordinator {
        runtimeCoordinator.sessionDependencies.sessionCoordinator
    }

    private var chatViewModel: ChatViewModel {
        runtimeCoordinator.sessionDependencies.chatViewModel
    }

    @State private var viewModel: AgentsViewModel?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 280, maximum: 360), spacing: 16),
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar

            staleWarningBanner

            if !appState.grokFound {
                grokMissingState
            } else if viewModel?.isLoading == true, viewModel?.agents.isEmpty == true {
                loadingState
            } else {
                content
            }
        }
        .background(AppColors.background)
        .task {
            ensureViewModel()
            await viewModel?.refresh()
        }
        .sheet(item: editorSheetBinding) { context in
            if let viewModel {
                let originalName = originalName(for: context.mode)

                AgentEditorView(
                    mode: context.mode,
                    document: editorDocumentBinding,
                    originalName: originalName,
                    existingUserAgentNames: viewModel.existingUserAgentNames(excluding: originalName),
                    isReadOnly: isReadOnly(mode: context.mode),
                    saveError: viewModel.editorSaveError,
                    opensInRawYAML: context.opensInRawYAML,
                    initialRawContent: context.initialRawContent,
                    onCancel: { viewModel.editorContext = nil },
                    onSave: {
                        Task {
                            _ = await viewModel.saveEditor(
                                document: context.document,
                                originalName: originalName
                            )
                        }
                    },
                    onSaveAndChat: {
                        Task {
                            let saved = await viewModel.saveEditor(
                                document: context.document,
                                originalName: originalName
                            )
                            if saved {
                                await chatWithAgent(named: context.document.name)
                            }
                        }
                    }
                )
            }
        }
        .alert(
            "Delete Agent?",
            isPresented: deleteAlertBinding,
            presenting: viewModel?.agentPendingDeletion
        ) { agent in
            Button("Delete", role: .destructive) {
                Task { await viewModel?.deleteConfirmedAgent() }
            }
            Button("Cancel", role: .cancel) {
                viewModel?.agentPendingDeletion = nil
            }
        } message: { agent in
            Text("Remove \"\(agent.name)\" from ~/.grok/agents/? This cannot be undone.")
        }
        .alert(
            "Agent Error",
            isPresented: errorAlertBinding,
            actions: {
                Button("OK") {
                    viewModel?.errorMessage = nil
                }
            },
            message: {
                if let message = viewModel?.errorMessage {
                    Text(message)
                }
            }
        )
    }

    // MARK: - Sections

    private var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Agents")
                    .font(AppTypography.largeTitle())

                Text("Profiles discovered via grok inspect and ~/.grok/agents/")
                    .font(AppTypography.callout())
                    .foregroundStyle(AppColors.secondaryText)
            }

            Spacer()

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(AppColors.secondaryText)

                TextField("Search agents", text: searchBinding)
                    .textFieldStyle(.plain)
                    .frame(width: 220)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AppColors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }

            Button {
                Task { await viewModel?.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("Refresh agent inventory")

            Button {
                viewModel?.createAgent()
            } label: {
                Label("New Agent", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColors.accent)
            .disabled(!appState.grokFound)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            if let viewModel {
                if viewModel.filteredAgents.isEmpty {
                    emptyState(hasAgents: !viewModel.agents.isEmpty)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(viewModel.filteredAgents) { agent in
                            AgentCardView(
                                agent: agent,
                                modelLabel: viewModel.modelForAgent(agent),
                                onEdit: { viewModel.editAgent(agent) },
                                onChat: { Task { await chatWithAgent(named: agent.name) } },
                                onDuplicate: { viewModel.duplicateAgent(agent) },
                                onDelete: { viewModel.confirmDelete(agent) },
                                onOpen: { viewModel.viewAgent(agent) }
                            )
                        }
                    }
                    .padding(24)
                }
            }
        }
    }

    private var loadingState: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(0..<6, id: \.self) { _ in
                    AgentCardSkeletonView()
                }
            }
            .padding(24)
        }
        .overlay(alignment: .bottom) {
            Text("Loading agents from grok inspect…")
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
                .padding(.bottom, 20)
        }
    }

    private var grokMissingState: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(AppColors.secondaryText)

            Text("Configure Grok CLI to browse agents")
                .font(AppTypography.title())

            Text("Set a valid grok binary path in Settings, then return here to inspect available agent profiles.")
                .font(AppTypography.body())
                .foregroundStyle(AppColors.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            Button("Open Settings") {
                appState.selectedSidebarItem = .settings
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColors.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    @ViewBuilder
    private func emptyState(hasAgents: Bool) -> some View {
        VStack(spacing: 16) {
            Image(systemName: hasAgents ? "magnifyingglass" : "person.crop.circle.badge.plus")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(AppColors.secondaryText.opacity(0.7))

            Text(hasAgents ? "No matching agents" : "Create your first agent")
                .font(AppTypography.title())

            Text(
                hasAgents
                    ? "Try a different search term."
                    : "Built-in agents appear when grok inspect succeeds. Add custom profiles in ~/.grok/agents/."
            )
            .font(AppTypography.body())
            .foregroundStyle(AppColors.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)

            if !hasAgents {
                Button {
                    viewModel?.createAgent()
                } label: {
                    Label("Create Agent", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(AppColors.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
    }

    @ViewBuilder
    private var staleWarningBanner: some View {
        if let viewModel, viewModel.isStale {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Showing cached agent list")
                        .font(AppTypography.callout())
                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }

                Spacer()

                Button("Retry") {
                    Task { await viewModel.refresh() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.12))
        }
    }

    // MARK: - Bindings & Actions

    private func ensureViewModel() {
        if viewModel == nil {
            viewModel = AgentsViewModel(agentStore: agentStore, settingsStore: settingsStore)
        }
    }

    private var searchBinding: Binding<String> {
        Binding(
            get: { viewModel?.searchText ?? "" },
            set: { viewModel?.searchText = $0 }
        )
    }

    private var editorSheetBinding: Binding<AgentEditorContext?> {
        Binding(
            get: { viewModel?.editorContext },
            set: { viewModel?.editorContext = $0 }
        )
    }

    private var editorDocumentBinding: Binding<AgentFileDocument> {
        Binding(
            get: { viewModel?.editorContext?.document ?? .blankTemplate() },
            set: { newValue in
                guard var context = viewModel?.editorContext else { return }
                context.document = newValue
                viewModel?.editorContext = context
            }
        )
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel?.agentPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel?.agentPendingDeletion = nil
                }
            }
        )
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel?.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel?.errorMessage = nil
                }
            }
        )
    }

    private func originalName(for mode: AgentEditorMode) -> String? {
        switch mode {
        case .create:
            return nil
        case .edit(let name):
            return name
        case .view:
            return nil
        }
    }

    private func isReadOnly(mode: AgentEditorMode) -> Bool {
        if case .view = mode {
            return true
        }
        return false
    }

    private func chatWithAgent(named agentName: String) async {
        guard appState.grokFound else { return }

        let cwdPath = settingsStore.settings.defaultCwd
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cwdPath, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            chatViewModel.showError(
                from: SessionCoordinatorError.invalidDefaultWorkingDirectory(path: cwdPath)
            )
            return
        }

        let model = viewModel?.agents.first(where: { $0.name == agentName })?.model
            ?? settingsStore.settings.defaultModel

        guard viewModel?.agentExists(named: agentName) == true else {
            chatViewModel.showError(from: SessionCoordinatorError.agentNotFound(name: agentName))
            return
        }

        do {
            try await sessionCoordinator.createNewSession(
                cwd: URL(fileURLWithPath: cwdPath, isDirectory: true),
                agent: agentName,
                model: model,
                knownAgentNames: viewModel?.knownAgentNames()
            )
            appState.selectedSidebarItem = .sessions
            appState.selectedSessionID = sessionCoordinator.activeSession?.id
        } catch {
            chatViewModel.showError(from: error)
        }
    }
}
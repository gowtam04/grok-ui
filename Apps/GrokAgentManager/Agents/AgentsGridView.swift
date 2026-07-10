import SwiftUI
import GrokDomain

/// Agents inventory grid with search, create, and editor sheet.
struct AgentsGridView: View {
    @Environment(AppModel.self) private var appModel
    @Bindable var model: AgentsModel

    @State private var editorModel: AgentEditorModel?
    @State private var pendingDelete: AgentProfile?
    @State private var actionError: String?

    private let columns = [
        GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 16),
    ]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().opacity(0.5)
            content
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            await model.refresh(projectCwd: appModel.chat.cwd)
        }
        .onChange(of: appModel.chat.cwd) { _, cwd in
            Task { await model.refresh(projectCwd: cwd) }
        }
        .sheet(item: $editorModel) { editor in
            AgentEditorSheet(
                model: editor,
                onSave: { profile in
                    Task { await save(profile, andChat: false) }
                },
                onCancel: {
                    editorModel = nil
                    model.cancelEditor()
                },
                onSaveAndChat: { profile in
                    Task { await save(profile, andChat: true) }
                }
            )
            .frame(minWidth: 620, minHeight: 500)
        }
        .confirmationDialog(
            "Delete agent “\(pendingDelete?.name ?? "")”?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let agent = pendingDelete {
                    Task { await delete(agent) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text("This removes the markdown file from ~/.grok/agents. Sessions that referenced it keep their history.")
        }
        .alert("Agents", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Agents")
                    .font(.title2.weight(.semibold))
                Text("User, project, and built-in profiles")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.tertiary)
                TextField("Filter agents", text: $model.filterText)
                    .textFieldStyle(.plain)
                    .frame(width: 180)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                Capsule().fill(Color.primary.opacity(0.06))
            }

            Button {
                Task { await model.refresh(projectCwd: appModel.chat.cwd) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Refresh inventory")

            Button {
                model.beginCreate()
                if let draft = model.editingAgent {
                    editorModel = AgentEditorModel(profile: draft, isNew: true)
                }
            } label: {
                Label("New Agent", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.agents.isEmpty {
            ProgressView("Loading agents…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.filteredAgents.isEmpty {
            EmptyStateView(
                systemImage: "person.3",
                title: model.filterText.isEmpty ? "No agents found" : "No matches",
                message: model.filterText.isEmpty
                    ? "Create a user agent or run inspect to discover built-ins."
                    : "Try a different filter.",
                actionTitle: model.filterText.isEmpty ? "Create Agent" : nil,
                action: model.filterText.isEmpty
                    ? {
                        model.beginCreate()
                        if let draft = model.editingAgent {
                            editorModel = AgentEditorModel(profile: draft, isNew: true)
                        }
                    }
                    : nil
            )
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let loadError = model.loadError {
                        Text(loadError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 4)
                    }

                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(model.filteredAgents, id: \.nameSourceKey) { agent in
                            AgentCardView(
                                agent: agent,
                                onEdit: { openEditor(agent) },
                                onChat: { chatWith(agent) },
                                onDuplicate: {
                                    Task { await duplicate(agent) }
                                },
                                onDelete: agent.isEditable
                                    ? { pendingDelete = agent }
                                    : nil
                            )
                        }
                    }
                }
                .padding(24)
            }
        }
    }

    // MARK: - Actions

    private func openEditor(_ agent: AgentProfile) {
        model.beginEdit(agent)
        editorModel = AgentEditorModel(profile: agent, isNew: false)
    }

    private func save(_ profile: AgentProfile, andChat: Bool) async {
        do {
            try await model.saveEditor(profile, projectCwd: appModel.chat.cwd)
            editorModel = nil
            // Keep chat inventory in sync.
            appModel.chat.availableAgents = model.agents
            if andChat {
                await appModel.startChat(withAgent: profile.name)
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func delete(_ agent: AgentProfile) async {
        do {
            try await model.delete(agent, projectCwd: appModel.chat.cwd)
            appModel.chat.availableAgents = model.agents
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func duplicate(_ agent: AgentProfile) async {
        do {
            try await model.duplicate(agent, projectCwd: appModel.chat.cwd)
            appModel.chat.availableAgents = model.agents
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func chatWith(_ agent: AgentProfile) {
        Task { await appModel.startChat(withAgent: agent.name) }
    }
}

/// Wrapper so `@Bindable` works for the editor sheet content.
private struct AgentEditorSheet: View {
    @Bindable var model: AgentEditorModel
    var onSave: (AgentProfile) -> Void
    var onCancel: () -> Void
    var onSaveAndChat: ((AgentProfile) -> Void)?

    var body: some View {
        AgentEditorView(
            model: model,
            onSave: onSave,
            onCancel: onCancel,
            onSaveAndChat: onSaveAndChat
        )
    }
}

private extension AgentProfile {
    /// Unique grid id when names collide across sources.
    var nameSourceKey: String { "\(source.rawValue)::\(name)" }
}

#Preview {
    AgentsGridView(model: AgentsModel(services: AppServices()))
        .environment(AppModel())
        .frame(width: 900, height: 640)
        .preferredColorScheme(.dark)
}

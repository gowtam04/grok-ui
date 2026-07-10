import Foundation
import GrokAgentFiles
import GrokBridge
import GrokDomain

/// Agent inventory list, filter, and CRUD navigation.
@MainActor
@Observable
final class AgentsModel {
    private(set) var agents: [AgentProfile] = []
    var filterText: String = ""
    var isLoading = false
    var loadError: String?
    /// Editor sheet / navigation target.
    var editingAgent: AgentProfile?
    var isCreating = false

    private let services: AppServices
    /// Last successful inspect agents (for offline merge fallback).
    private var lastInspectAgents: [InspectAgentSummary]?

    init(services: AppServices) {
        self.services = services
    }

    var filteredAgents: [AgentProfile] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return agents }
        return agents.filter { agent in
            agent.name.localizedCaseInsensitiveContains(query)
                || (agent.description?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var userAgents: [AgentProfile] {
        agents.filter { $0.source == .user }
    }

    var hasUserAgents: Bool {
        !userAgents.isEmpty
    }

    // MARK: - Load

    func refresh(projectCwd: String?) async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        var inspectSummaries: [InspectAgentSummary]? = lastInspectAgents
        do {
            let snapshot = try await services.inspect(cwd: projectCwd)
            // Built-ins only for merge — user/project come from filesystem.
            let builtIns = snapshot.agents.filter { $0.domainSource == .builtIn }
            inspectSummaries = builtIns.map {
                InspectAgentSummary(name: $0.name, description: $0.description, model: nil)
            }
            lastInspectAgents = inspectSummaries
        } catch {
            // Non-fatal: still list filesystem agents; surface soft error.
            if lastInspectAgents == nil {
                loadError = "Couldn’t refresh built-in agents: \(error.localizedDescription)"
            }
        }

        do {
            agents = try await services.agentRepository.listMerged(
                inspectAgents: inspectSummaries,
                projectCwd: projectCwd
            )
        } catch {
            loadError = error.localizedDescription
            agents = []
        }
    }

    // MARK: - CRUD

    func beginCreate() {
        isCreating = true
        editingAgent = AgentProfile(
            name: "",
            description: "",
            model: nil,
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: [:],
            promptBody: "You are a helpful coding agent.\n",
            source: .user,
            filePath: nil,
            isEditable: true,
            parseError: nil
        )
    }

    func beginEdit(_ agent: AgentProfile) {
        isCreating = false
        editingAgent = agent
    }

    func cancelEditor() {
        editingAgent = nil
        isCreating = false
    }

    func saveEditor(_ profile: AgentProfile, projectCwd: String?) async throws {
        try await services.agentRepository.saveUserAgent(profile)
        editingAgent = nil
        isCreating = false
        await refresh(projectCwd: projectCwd)
    }

    func delete(_ agent: AgentProfile, projectCwd: String?) async throws {
        guard agent.isEditable, agent.source == .user else { return }
        try await services.agentRepository.deleteUserAgent(name: agent.name)
        await refresh(projectCwd: projectCwd)
    }

    func duplicate(_ agent: AgentProfile, projectCwd: String?) async throws {
        let base = agent.name.hasSuffix("-copy") ? agent.name : "\(agent.name)-copy"
        if agent.source == .user, agent.isEditable {
            _ = try await services.agentRepository.duplicateUserAgent(name: agent.name, newName: base)
        } else {
            // Built-in / project: create a user copy from in-memory profile.
            var copy = agent
            copy.name = base
            copy.source = .user
            copy.isEditable = true
            copy.filePath = nil
            try await services.agentRepository.saveUserAgent(copy)
        }
        await refresh(projectCwd: projectCwd)
    }
}

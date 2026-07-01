import Foundation
import Observation

enum AgentEditorMode: Equatable {
    case create
    case edit(name: String)
    case view(name: String)
}

struct AgentEditorContext: Identifiable, Equatable {
    let id = UUID()
    let mode: AgentEditorMode
    var document: AgentFileDocument
    var opensInRawYAML = false
    var initialRawContent: String?
}

@MainActor
@Observable
final class AgentsViewModel {
    var agents: [AgentProfile] = []
    var searchText = ""
    var isLoading = false
    var isStale = false
    var errorMessage: String?
    var editorContext: AgentEditorContext?
    var editorSaveError: String?
    var agentPendingDeletion: AgentProfile?

    private let agentStore: AgentStore
    private let settingsStore: SettingsStore

    init(agentStore: AgentStore, settingsStore: SettingsStore) {
        self.agentStore = agentStore
        self.settingsStore = settingsStore
    }

    var filteredAgents: [AgentProfile] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return agents }

        return agents.filter { agent in
            agent.name.localizedCaseInsensitiveContains(query)
                || (agent.description?.localizedCaseInsensitiveContains(query) ?? false)
                || agent.source.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    var hasUserAgents: Bool {
        agents.contains { $0.source == .user }
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        let cwd = workingDirectoryURL()
        let result = await agentStore.listAgentsUsingCacheOnFailure(cwd: cwd)
        agents = sortedAgents(result.agents)
        isStale = result.isStale
        errorMessage = result.error?.localizedDescription
    }

    func createAgent() {
        editorSaveError = nil
        editorContext = AgentEditorContext(mode: .create, document: .blankTemplate())
    }

    func editAgent(_ agent: AgentProfile) {
        guard agent.isEditable else {
            viewAgent(agent)
            return
        }

        editorSaveError = nil

        do {
            let document = try agentStore.loadForEdit(name: agent.name)
            editorContext = AgentEditorContext(mode: .edit(name: agent.name), document: document)
        } catch {
            if agent.parseError != nil,
               let rawContent = try? agentStore.loadRawContent(for: agent.name) {
                editorContext = AgentEditorContext(
                    mode: .edit(name: agent.name),
                    document: .blankTemplate(),
                    opensInRawYAML: true,
                    initialRawContent: rawContent
                )
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    func viewAgent(_ agent: AgentProfile) {
        if agent.isEditable {
            editAgent(agent)
            return
        }

        if let filePath = agent.filePath,
           let content = try? String(contentsOf: filePath, encoding: .utf8),
           let document = try? AgentFileParser.parse(content) {
            editorContext = AgentEditorContext(mode: .view(name: agent.name), document: document)
            return
        }

        editorContext = AgentEditorContext(
            mode: .view(name: agent.name),
            document: AgentFileDocument(
                name: agent.name,
                description: agent.description,
                model: agent.model,
                tools: nil,
                disallowedTools: nil,
                rawFrontmatter: [:],
                promptBody: ""
            )
        )
    }

    func duplicateAgent(_ agent: AgentProfile) {
        guard agent.isEditable else { return }

        do {
            let document = try agentStore.duplicate(name: agent.name)
            editorContext = AgentEditorContext(mode: .create, document: document)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmDelete(_ agent: AgentProfile) {
        guard agent.isEditable else { return }
        agentPendingDeletion = agent
    }

    func deleteConfirmedAgent() async {
        guard let agent = agentPendingDeletion else { return }
        agentPendingDeletion = nil

        do {
            try agentStore.delete(name: agent.name)
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveEditor(document: AgentFileDocument, originalName: String?) async -> Bool {
        editorSaveError = nil

        do {
            try agentStore.save(document, originalName: originalName)
            editorContext = nil
            await refresh()
            return true
        } catch {
            editorSaveError = error.localizedDescription
            return false
        }
    }

    func knownAgentNames() -> Set<String> {
        agentStore.knownAgentNames(from: agents)
    }

    func agentExists(named name: String) -> Bool {
        agents.contains { $0.name == name && $0.parseError == nil }
    }

    func validation(for document: AgentFileDocument, originalName: String?) -> AgentValidationResult {
        let validator = AgentValidator()
        let existingNames = userAgentNamesFromDisk(excluding: originalName)
        let mode: ValidationMode = originalName == nil ? .create : .update
        return validator.validate(
            document,
            mode: mode,
            existingUserAgentNames: existingNames,
            originalName: originalName
        )
    }

    func existingUserAgentNames(excluding excludedName: String? = nil) -> Set<String> {
        userAgentNamesFromDisk(excluding: excludedName)
    }

    func modelForAgent(_ agent: AgentProfile) -> String {
        agent.model ?? settingsStore.settings.defaultModel
    }

    // MARK: - Private

    private func workingDirectoryURL() -> URL? {
        let path = settingsStore.settings.defaultCwd
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return nil
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func sortedAgents(_ agents: [AgentProfile]) -> [AgentProfile] {
        agents.sorted { lhs, rhs in
            let lhsRank = sourceRank(lhs.source)
            let rhsRank = sourceRank(rhs.source)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func sourceRank(_ source: AgentSource) -> Int {
        switch source {
        case .user:
            return 0
        case .project:
            return 1
        case .builtin:
            return 2
        case .plugin:
            return 3
        }
    }

    private func userAgentNamesFromDisk(excluding excludedName: String?) -> Set<String> {
        let directory = agentStore.userAgentsDirectory
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var names = Set<String>()
        for url in urls where url.pathExtension == "md" {
            let name = url.deletingPathExtension().lastPathComponent
            if let excludedName, excludedName == name {
                continue
            }
            names.insert(name)
        }
        return names
    }
}
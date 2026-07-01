import Foundation

struct AgentProfile: Identifiable, Equatable, Hashable {
    var id: String { name }
    let name: String
    let description: String?
    let model: String?
    let source: AgentSource
    let filePath: URL?
    let isEditable: Bool
    let parseError: String?

    init(
        name: String,
        description: String? = nil,
        model: String? = nil,
        source: AgentSource,
        filePath: URL? = nil,
        isEditable: Bool? = nil,
        parseError: String? = nil
    ) {
        self.name = name
        self.description = description
        self.model = model
        self.source = source
        self.filePath = filePath
        self.isEditable = isEditable ?? (source == .user)
        self.parseError = parseError
    }

    static func fromInspect(_ agent: InspectAgent) -> AgentProfile {
        let source = AgentSource(rawValue: agent.source.type) ?? .builtin
        let filePath = agent.source.path.map { URL(fileURLWithPath: $0) }

        return AgentProfile(
            name: agent.name,
            description: agent.description,
            model: agent.model,
            source: source,
            filePath: filePath,
            isEditable: source == .user
        )
    }
}

struct AgentFileDocument: Equatable {
    var name: String
    var description: String?
    var model: String?
    var tools: String?
    var disallowedTools: String?
    var rawFrontmatter: [String: String]
    var promptBody: String

    static func blankTemplate() -> AgentFileDocument {
        AgentFileDocument(
            name: "",
            description: nil,
            model: "grok-build",
            tools: nil,
            disallowedTools: nil,
            rawFrontmatter: [:],
            promptBody: "You are a helpful assistant.\n"
        )
    }
}

enum AgentStoreError: LocalizedError, Equatable {
    case grokUnavailable
    case agentNotFound(String)
    case agentNotEditable(String)
    case fileAlreadyExists(String)
    case validationFailed(String)
    case ioFailed(String)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .grokUnavailable:
            return "Grok CLI is not available."
        case .agentNotFound(let name):
            return "Agent \"\(name)\" was not found."
        case .agentNotEditable(let name):
            return "Agent \"\(name)\" is read-only."
        case .fileAlreadyExists(let name):
            return "An agent named \"\(name)\" already exists."
        case .validationFailed(let message):
            return message
        case .ioFailed(let message):
            return message
        case .parseFailed(let message):
            return message
        }
    }
}
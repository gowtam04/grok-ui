import Foundation

/// Business view of an agent (inventory + editor).
public struct AgentProfile: Codable, Equatable, Sendable {
    public var name: String
    public var description: String?
    public var model: String?
    public var tools: String?
    public var disallowedTools: String?
    public var extraFrontmatter: [String: String]
    public var promptBody: String
    public var source: AgentSource
    public var filePath: String?
    public var isEditable: Bool
    public var parseError: String?

    public init(
        name: String,
        description: String?,
        model: String?,
        tools: String?,
        disallowedTools: String?,
        extraFrontmatter: [String: String],
        promptBody: String,
        source: AgentSource,
        filePath: String?,
        isEditable: Bool,
        parseError: String?
    ) {
        self.name = name
        self.description = description
        self.model = model
        self.tools = tools
        self.disallowedTools = disallowedTools
        self.extraFrontmatter = extraFrontmatter
        self.promptBody = promptBody
        self.source = source
        self.filePath = filePath
        self.isEditable = isEditable
        self.parseError = parseError
    }
}

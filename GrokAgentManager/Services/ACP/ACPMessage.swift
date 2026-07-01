import Foundation

// MARK: - JSON-RPC envelope

enum ACPJSONRPCID: Codable, Equatable, Hashable {
    case int(Int)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intValue = try? container.decode(Int.self) {
            self = .int(intValue)
            return
        }
        if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "ACPJSONRPCID must be Int or String"
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        }
    }
}

struct ACPJSONRPCRequest<P: Codable>: Codable, Equatable where P: Equatable {
    let jsonrpc: String
    let id: ACPJSONRPCID
    let method: String
    let params: P

    init(id: ACPJSONRPCID, method: String, params: P) {
        self.jsonrpc = "2.0"
        self.id = id
        self.method = method
        self.params = params
    }
}

struct ACPJSONRPCResponse<R: Codable>: Codable, Equatable where R: Equatable {
    let jsonrpc: String
    let id: ACPJSONRPCID?
    let result: R
    let error: ACPRPCError?
}

struct ACPRPCError: Codable, Equatable {
    let code: Int
    let message: String
}

struct ACPNotification: Decodable, Equatable {
    let jsonrpc: String
    let method: String
    let params: SessionUpdateNotification
}

// MARK: - Initialize

struct InitializeParams: Codable, Equatable {
    let protocolVersion: Int
    let clientCapabilities: ClientCapabilities
}

struct ClientCapabilities: Codable, Equatable {
    let fs: FilesystemCapabilities
    let terminal: Bool
}

struct FilesystemCapabilities: Codable, Equatable {
    let readTextFile: Bool
    let writeTextFile: Bool
}

struct InitializeResult: Codable, Equatable {
    let protocolVersion: Int
}

// MARK: - Session lifecycle

struct SessionNewParams: Codable, Equatable {
    let cwd: String
    let mcpServers: [String]
    let meta: SessionNewMeta?

    enum CodingKeys: String, CodingKey {
        case cwd
        case mcpServers
        case meta = "_meta"
    }
}

struct SessionNewMeta: Codable, Equatable {
    let agentProfile: String?
}

struct SessionNewResult: Codable, Equatable {
    let sessionId: String
}

struct SessionLoadParams: Codable, Equatable {
    let sessionId: String
    let cwd: String
    let mcpServers: [String]
}

struct SessionLoadResult: Codable, Equatable {
    let sessionId: String?
}

struct SessionPromptParams: Codable, Equatable {
    let sessionId: String
    let prompt: [PromptContentBlock]
}

struct PromptContentBlock: Codable, Equatable {
    let type: String
    let text: String
}

/// Content block in `session/update` notifications (grok 0.2.77+).
struct ACPContentBlock: Codable, Equatable {
    let type: String
    let text: String?
}

struct SessionPromptResult: Codable, Equatable {
    let stopReason: String?
}

// MARK: - Notifications

struct SessionUpdateNotification: Codable, Equatable {
    let sessionId: String
    let update: SessionUpdatePayload
}

struct ACPPlanItem: Codable, Equatable {
    let content: String?
    let text: String?
    let status: String?

    var resolvedContent: String {
        let value = (content ?? text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }
}

struct SessionUpdatePayload: Codable, Equatable {
    let sessionUpdate: String
    let text: String?
    let content: ACPContentBlock?
    let tool: String?
    let title: String?
    let status: String?
    let toolCallId: String?
    let result: String?
    let arguments: String?
    let isSubagent: Bool?
    let items: [ACPPlanItem]?

    /// Resolved streaming text from either legacy `text` or grok 0.2.77 `content` blocks.
    var resolvedChunkText: String {
        if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        if let blockText = content?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
           !blockText.isEmpty {
            return blockText
        }
        return ""
    }

    init(
        sessionUpdate: String,
        text: String? = nil,
        content: ACPContentBlock? = nil,
        tool: String? = nil,
        title: String? = nil,
        status: String? = nil,
        toolCallId: String? = nil,
        result: String? = nil,
        arguments: String? = nil,
        isSubagent: Bool? = nil,
        items: [ACPPlanItem]? = nil
    ) {
        self.sessionUpdate = sessionUpdate
        self.text = text
        self.content = content
        self.tool = tool
        self.title = title
        self.status = status
        self.toolCallId = toolCallId
        self.result = result
        self.arguments = arguments
        self.isSubagent = isSubagent
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionUpdate = try container.decode(String.self, forKey: .sessionUpdate)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        content = try container.decodeIfPresent(ACPContentBlock.self, forKey: .content)
        tool = try container.decodeIfPresent(String.self, forKey: .tool)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        toolCallId = try container.decodeIfPresent(String.self, forKey: .toolCallId)
        result = try container.decodeIfPresent(String.self, forKey: .result)
        isSubagent = try container.decodeIfPresent(Bool.self, forKey: .isSubagent)
        items = try container.decodeIfPresent([ACPPlanItem].self, forKey: .items)
        arguments = Self.decodeArgumentsSummary(from: container)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sessionUpdate, forKey: .sessionUpdate)
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(content, forKey: .content)
        try container.encodeIfPresent(tool, forKey: .tool)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(status, forKey: .status)
        try container.encodeIfPresent(toolCallId, forKey: .toolCallId)
        try container.encodeIfPresent(result, forKey: .result)
        try container.encodeIfPresent(arguments, forKey: .arguments)
        try container.encodeIfPresent(isSubagent, forKey: .isSubagent)
        try container.encodeIfPresent(items, forKey: .items)
    }

    private enum CodingKeys: String, CodingKey {
        case sessionUpdate
        case text
        case content
        case tool
        case title
        case status
        case toolCallId
        case result
        case arguments
        case isSubagent
        case items
    }

    private static func decodeArgumentsSummary(from container: KeyedDecodingContainer<CodingKeys>) -> String? {
        guard container.contains(.arguments) else { return nil }

        if let stringValue = try? container.decode(String.self, forKey: .arguments) {
            return truncateSummary(stringValue)
        }

        if let objectValue = try? container.decode([String: ACPJSONScalar].self, forKey: .arguments) {
            let pairs = objectValue
                .sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value.description)" }
            return truncateSummary(pairs.joined(separator: ", "))
        }

        return nil
    }

    private static func truncateSummary(_ value: String, limit: Int = 240) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit)) + "…"
    }
}

private enum ACPJSONScalar: Decodable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
            return
        }
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
            return
        }
        if let value = try? container.decode(Int.self) {
            self = .int(value)
            return
        }
        if let value = try? container.decode(Double.self) {
            self = .double(value)
            return
        }
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unsupported JSON scalar for tool arguments"
        )
    }

    var description: String {
        switch self {
        case .string(let value):
            return value
        case .int(let value):
            return String(value)
        case .double(let value):
            return String(value)
        case .bool(let value):
            return value ? "true" : "false"
        case .null:
            return "null"
        }
    }
}

enum ACPNotificationEvent: Equatable {
    case sessionUpdate(SessionUpdateNotification)
    case other(method: String)
}

// MARK: - Permission requests (incoming from agent)

struct PermissionOption: Codable, Equatable {
    let optionId: String
    let name: String
    let kind: String
}

struct RequestPermissionToolCall: Codable, Equatable {
    let toolCallId: String?
    let tool: String?
    let title: String?
}

struct RequestPermissionParams: Codable, Equatable {
    let sessionId: String
    let toolCall: RequestPermissionToolCall
    let options: [PermissionOption]
}

struct RequestPermissionOutcome: Codable, Equatable {
    let outcome: String
    let optionId: String?

    static func selected(optionId: String) -> RequestPermissionOutcome {
        RequestPermissionOutcome(outcome: "selected", optionId: optionId)
    }

    static let cancelled = RequestPermissionOutcome(outcome: "cancelled", optionId: nil)
}

struct RequestPermissionResult: Codable, Equatable {
    let outcome: RequestPermissionOutcome
}

struct ACPJSONRPCResultResponse<R: Codable>: Encodable where R: Equatable {
    let jsonrpc: String
    let id: ACPJSONRPCID
    let result: R

    init(id: ACPJSONRPCID, result: R) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = result
    }
}
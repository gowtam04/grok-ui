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

struct SessionPromptResult: Codable, Equatable {
    let stopReason: String?
}

// MARK: - Notifications

struct SessionUpdateNotification: Codable, Equatable {
    let sessionId: String
    let update: SessionUpdatePayload
}

struct SessionUpdatePayload: Codable, Equatable {
    let sessionUpdate: String
    let text: String?
    let tool: String?
    let title: String?
    let status: String?
    let toolCallId: String?
    let result: String?
}

enum ACPNotificationEvent: Equatable {
    case sessionUpdate(SessionUpdateNotification)
    case other(method: String)
}
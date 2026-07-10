import Foundation

// MARK: - Wire notes (grok 0.2.93 ACP spike)
//
// Authoritative live wire: `docs/progress/phase-4-acp-spike.md`.
// Where generic `api-design.md` §2 diverges, the spike wins.
//
// Process launch (flags on parent `grok`, not on `agent stdio` subcommand):
//   grok --cwd <abs> [--always-approve] [--model <id>] [--agent <name>] agent stdio
//
// Framing: NDJSON (one JSON-RPC object per line) on stdin/stdout; stderr is logs.
//
// Methods used in v1:
//   initialize → session/new → session/prompt
// Notifications: session/update (sessionUpdate discriminator)
// session/new **requires** `mcpServers` (use `[]`); optional `_meta.agentProfile`.
// session/prompt **requires** `sessionId`; prompt is `[{type:"text",text:…}]`.
// Turn end: session/prompt result `{stopReason:"end_turn",…}` — client emits turnComplete.
// Auth: cached_token works with ~/.grok/auth.json; no explicit authenticate in v1.

/// Protocol version string sent in `initialize` params (spike client value).
///
/// Server may reply with a different shape (e.g. numeric `protocolVersion: 1`);
/// we accept any successful result and do not renegotiate in v1.
public enum ACPProtocol {
    public static let clientProtocolVersion = "2024-11-05"
    public static let clientName = "GrokAgentManager"
    public static let clientVersion = "0.1.0"
}

/// JSON-RPC 2.0 method names used by ACPClient.
public enum ACPMethod {
    public static let initialize = "initialize"
    public static let sessionNew = "session/new"
    public static let sessionPrompt = "session/prompt"
    public static let sessionUpdate = "session/update"
}

/// Result of a successful `session/new`.
public struct ACPSessionNewResult: Sendable, Equatable {
    public var sessionId: String

    public init(sessionId: String) {
        self.sessionId = sessionId
    }
}

/// Result of a successful `session/prompt`.
public struct ACPPromptResult: Sendable, Equatable {
    /// e.g. `"end_turn"` from live spike.
    public var stopReason: String?

    public init(stopReason: String? = nil) {
        self.stopReason = stopReason
    }
}

/// Decoded JSON-RPC notification (no `id`).
///
/// Not `Sendable` — params are untyped JSON (`Any`). Cross-isolation use is
/// confined to the connection pump / ACPClient (both `@unchecked Sendable`).
public struct JSONRPCNotification {
    public var method: String
    /// Unstructured params dictionary (JSON object).
    public var params: [String: Any]?

    public init(method: String, params: [String: Any]?) {
        self.method = method
        self.params = params
    }
}

/// Decoded JSON-RPC response (has `id`).
///
/// Not `Sendable` — `result` is untyped JSON. Used only on the connection pump.
public struct JSONRPCResponse {
    public var id: JSONRPCID
    public var result: Any?
    public var error: JSONRPCError?

    public init(id: JSONRPCID, result: Any? = nil, error: JSONRPCError? = nil) {
        self.id = id
        self.result = result
        self.error = error
    }

    public var isError: Bool { error != nil }
}

/// JSON-RPC request/response id (int or string).
public enum JSONRPCID: Sendable, Hashable, CustomStringConvertible {
    case int(Int)
    case string(String)

    public var description: String {
        switch self {
        case .int(let n): return String(n)
        case .string(let s): return s
        }
    }

    /// Compare to a raw JSON value (NSNumber / String).
    public static func fromJSON(_ value: Any) -> JSONRPCID? {
        if let s = value as? String {
            return .string(s)
        }
        if let n = value as? Int {
            return .int(n)
        }
        if let n = value as? NSNumber {
            // Avoid treating Bool as number id.
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return .int(n.intValue)
        }
        return nil
    }

    public var jsonValue: Any {
        switch self {
        case .int(let n): return n
        case .string(let s): return s
        }
    }
}

/// JSON-RPC error object.
public struct JSONRPCError: Error, Sendable, Equatable, LocalizedError {
    public var code: Int
    public var message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// Errors specific to ACP / JSON-RPC connection lifecycle.
public enum ACPError: Error, Equatable, Sendable, LocalizedError {
    case notConnected
    case alreadyStarted
    case missingSessionId
    case invalidResponse(detail: String)
    case requestTimeout(method: String)
    case connectionClosed
    case processFailed(detail: String)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "ACP connection is not started"
        case .alreadyStarted:
            return "ACP client already started"
        case .missingSessionId:
            return "session/new did not return sessionId"
        case .invalidResponse(let detail):
            return "Invalid ACP response: \(detail)"
        case .requestTimeout(let method):
            return "ACP request timed out: \(method)"
        case .connectionClosed:
            return "ACP connection closed"
        case .processFailed(let detail):
            return detail
        }
    }
}

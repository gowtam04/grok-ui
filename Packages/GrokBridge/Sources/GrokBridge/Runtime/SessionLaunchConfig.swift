import Foundation

/// Parameters for binding a chat session to a local `grok` binary and transport.
public struct SessionLaunchConfig: Sendable, Equatable {
    /// Absolute path to the `grok` executable.
    public var grokPath: String
    /// Working directory for the session (`--cwd`).
    public var cwd: String
    /// Optional agent profile name (`--agent`).
    public var agentName: String?
    /// Optional model id (`--model`).
    public var model: String?
    /// When true, pass `--always-approve`.
    public var autoApproveTools: Bool
    /// Prefer ACP stdio when available. Phase 4+: try ACP first; on initialize
    /// failure fall back once to streaming-json with a non-fatal warning.
    public var preferACP: Bool

    public init(
        grokPath: String,
        cwd: String,
        agentName: String? = nil,
        model: String? = nil,
        autoApproveTools: Bool = false,
        preferACP: Bool = false
    ) {
        self.grokPath = grokPath
        self.cwd = cwd
        self.agentName = agentName
        self.model = model
        self.autoApproveTools = autoApproveTools
        self.preferACP = preferACP
    }
}

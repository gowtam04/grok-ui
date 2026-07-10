import Foundation

/// Transport-agnostic UI events produced by the bridge runtime.
public enum StreamEvent: Sendable, Equatable {
    case agentMessageChunk(String)
    case agentThoughtChunk(String)
    case toolCall(ToolCallRecord)
    case toolCallUpdate(ToolCallRecord)
    case plan(PlanSnapshot)
    case turnStarted
    case turnComplete
    case permissionRequest(PermissionRequest)
    case transport(TransportKind)
    case warning(String)
    case failed(String)
}

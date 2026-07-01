import Foundation

struct ToolCallPayload: Equatable {
    let grokToolCallId: String?
    let toolName: String
    let title: String?
    let status: ToolCallStatus
    let inputSummary: String?
    let isSubagent: Bool
}

struct ToolCallUpdatePayload: Equatable {
    let grokToolCallId: String?
    let status: ToolCallStatus?
    let outputSummary: String?
    let title: String?
}

struct PlanPayload: Equatable {
    let content: String
    let status: PlanItemStatus
}

enum StreamEvent: Equatable {
    case messageChunk(String)
    case thoughtChunk(String)
    case sessionId(String)
    case turnComplete(stopReason: String?)
    case error(GrokIntegrationError)
    case toolCall(ToolCallPayload)
    case toolCallUpdate(ToolCallUpdatePayload)
    case plan([PlanPayload])
}

// MARK: - ACP status mapping

enum ACPStatusMapper {
    static func toolCallStatus(from raw: String?) -> ToolCallStatus {
        switch raw?.lowercased() {
        case "pending":
            return .pending
        case "running", "in_progress", "in-progress":
            return .running
        case "complete", "completed", "done", "success":
            return .completed
        case "error", "failed", "failure":
            return .error
        default:
            return .pending
        }
    }

    static func planItemStatus(from raw: String?) -> PlanItemStatus {
        switch raw?.lowercased() {
        case "pending", "todo", "open":
            return .pending
        case "running", "in_progress", "in-progress", "active":
            return .in_progress
        case "complete", "completed", "done":
            return .completed
        case "cancelled", "canceled", "skipped":
            return .cancelled
        default:
            return .pending
        }
    }
}
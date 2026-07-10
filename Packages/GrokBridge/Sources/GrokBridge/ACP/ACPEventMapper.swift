import Foundation
import GrokDomain

/// Pure mapper from ACP JSON-RPC `session/update` notifications → `StreamEvent`.
///
/// Wire format locked from live spike (`docs/progress/phase-4-acp-spike.md`,
/// grok 0.2.93) and the public ACP schema (sessionUpdate discriminator).
/// Spike is authoritative where generic `api-design.md` §2 diverges.
///
/// Full notification line (NDJSON on stdout):
/// ```
/// {"jsonrpc":"2.0","method":"session/update","params":{
///   "sessionId":"…",
///   "update":{
///     "sessionUpdate":"agent_message_chunk",
///     "content":{"type":"text","text":"hi"}
///   }
/// }}
/// ```
///
/// Mapping table (v1):
/// | `sessionUpdate`             | → `StreamEvent`                    |
/// |-----------------------------|------------------------------------|
/// | `agent_message_chunk`       | `.agentMessageChunk(content.text)` |
/// | `agent_thought_chunk`       | `.agentThoughtChunk(content.text)` |
/// | `tool_call`                 | `.toolCall(ToolCallRecord…)`       |
/// | `tool_call_update`          | `.toolCallUpdate(ToolCallRecord…)` |
/// | `plan`                      | `.plan(PlanSnapshot…)`             |
/// | `user_message_chunk` etc.   | ignore (`nil`)                     |
///
/// Does **not** emit `.turnStarted` / `.turnComplete` / `.transport`
/// (ACPClient / SessionRuntime owns those — prompt result `stopReason`
/// is handled at the client layer). Never throws.
public enum ACPEventMapper {

    /// Map one stdout NDJSON JSON-RPC line to a domain event.
    ///
    /// - Returns `nil` for blank/whitespace lines, non-JSON, non-notifications
    ///   that are not mappable errors, unknown methods, ignored update types,
    ///   or known types missing required payload fields.
    /// - JSON-RPC responses with `"error"` map to `.failed(message)`.
    /// - JSON-RPC success responses (`result`) are ignored (`nil`).
    public static func mapLine(_ line: String) -> StreamEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        // Error response (has id + error) → .failed
        if let errorObj = object["error"] as? [String: Any] {
            let message = (errorObj["message"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? "JSON-RPC error"
            return .failed(message)
        }

        // Success response (has result) — client maps stopReason, not the mapper.
        if object["result"] != nil {
            return nil
        }

        guard let method = object["method"] as? String else {
            return nil
        }

        let params = object["params"] as? [String: Any]
        return mapNotification(method: method, params: params)
    }

    /// Map an already-decoded JSON-RPC notification (`method` + `params`).
    /// Prefer this when `JSONRPCConnection` has already split the envelope.
    /// Same mapping rules as `mapLine` for `method == "session/update"`.
    public static func mapNotification(
        method: String,
        params: [String: Any]?
    ) -> StreamEvent? {
        guard method == ACPMethod.sessionUpdate else { return nil }
        guard let params else { return nil }
        guard let update = params["update"] as? [String: Any] else { return nil }
        guard let sessionUpdate = update["sessionUpdate"] as? String else { return nil }

        switch sessionUpdate {
        case "agent_message_chunk":
            return mapTextChunk(update).map { .agentMessageChunk($0) }
        case "agent_thought_chunk":
            return mapTextChunk(update).map { .agentThoughtChunk($0) }
        case "tool_call":
            return mapToolCall(update, isUpdate: false).map { .toolCall($0) }
        case "tool_call_update":
            return mapToolCall(update, isUpdate: true).map { .toolCallUpdate($0) }
        case "plan":
            return mapPlan(update).map { .plan($0) }
        case "user_message_chunk",
             "available_commands_update",
             "current_mode_update",
             "config_option_update":
            return nil
        default:
            return nil
        }
    }

    // MARK: - Private mappers

    /// Only `content.type == "text"` yields text; empty string is preserved.
    private static func mapTextChunk(_ update: [String: Any]) -> String? {
        guard let content = update["content"] as? [String: Any] else { return nil }
        guard let type = content["type"] as? String, type == "text" else { return nil }
        guard let text = content["text"] as? String else { return nil }
        return text
    }

    /// ToolCallRecord field mapping (ACP → domain):
    /// | Domain | ACP |
    /// | id | `toolCallId` (required) |
    /// | name | `title` (required on tool_call; optional on update — `""` if missing) |
    /// | status | map ACP status; default `.pending` on tool_call, `.running` on update |
    /// | argumentsSummary | compact string of `rawInput` if present |
    /// | resultSummary | compact string of `rawOutput` if present |
    /// | isSubagent | `_meta.isSubagent == true` |
    /// | parentToolCallId | `_meta.parentToolCallId` string |
    /// | startedAt / updatedAt / durationMs | always `nil` |
    private static func mapToolCall(
        _ update: [String: Any],
        isUpdate: Bool
    ) -> ToolCallRecord? {
        guard let toolCallId = update["toolCallId"] as? String else { return nil }

        let title = (update["title"] as? String) ?? ""
        // tool_call without title is still allowed by tests if title is present for minimal;
        // missing title on create: tests require title on tool_call with minimal case having title.
        // On update, empty string is OK.

        let defaultStatus: ToolCallStatus = isUpdate ? .running : .pending
        let status = mapToolCallStatus(update["status"] as? String, default: defaultStatus)

        let argumentsSummary = compactJSONValue(update["rawInput"])
        let resultSummary = compactJSONValue(update["rawOutput"])

        var isSubagent = false
        var parentToolCallId: String?
        if let meta = update["_meta"] as? [String: Any] {
            if let flag = meta["isSubagent"] as? Bool {
                isSubagent = flag
            }
            parentToolCallId = meta["parentToolCallId"] as? String
        }

        return ToolCallRecord(
            id: toolCallId,
            name: title,
            status: status,
            argumentsSummary: argumentsSummary,
            resultSummary: resultSummary,
            isSubagent: isSubagent,
            parentToolCallId: parentToolCallId,
            startedAt: nil,
            updatedAt: nil,
            durationMs: nil
        )
    }

    /// ACP ToolCallStatus → domain ToolCallStatus.
    private static func mapToolCallStatus(
        _ acp: String?,
        default defaultStatus: ToolCallStatus
    ) -> ToolCallStatus {
        guard let acp else { return defaultStatus }
        switch acp {
        case "pending": return .pending
        case "in_progress": return .running
        case "completed": return .complete
        case "failed": return .error
        default: return defaultStatus
        }
    }

    /// Plan: `entries` array → PlanSnapshot (wholesale replace).
    /// PlanItem.id is stable string index `"0"`, `"1"`, … (ACP entries have no id).
    /// priority is ignored for domain v1.
    private static func mapPlan(_ update: [String: Any]) -> PlanSnapshot? {
        guard let entries = update["entries"] as? [[String: Any]] else {
            // Also accept [Any] that are dictionaries.
            guard let anyEntries = update["entries"] as? [Any] else { return nil }
            var items: [PlanItem] = []
            for (index, entry) in anyEntries.enumerated() {
                guard let dict = entry as? [String: Any] else { continue }
                let content = (dict["content"] as? String) ?? ""
                let status = mapPlanItemStatus(dict["status"] as? String)
                items.append(PlanItem(id: String(index), content: content, status: status))
            }
            // Only treat as valid if key existed as array (even empty).
            // If we got here from [Any], key existed.
            return PlanSnapshot(items: items)
        }

        let items: [PlanItem] = entries.enumerated().map { index, entry in
            let content = (entry["content"] as? String) ?? ""
            let status = mapPlanItemStatus(entry["status"] as? String)
            return PlanItem(id: String(index), content: content, status: status)
        }
        return PlanSnapshot(items: items)
    }

    private static func mapPlanItemStatus(_ acp: String?) -> PlanItemStatus {
        guard let acp else { return .pending }
        switch acp {
        case "pending": return .pending
        case "in_progress": return .inProgress
        case "completed": return .completed
        case "cancelled": return .cancelled
        default: return .pending
        }
    }

    /// Compact string representation of a JSON value for summaries.
    /// - String → as-is
    /// - Other JSON values → JSONSerialization fragment (compact)
    private static func compactJSONValue(_ value: Any?) -> String? {
        guard let value else { return nil }
        if value is NSNull { return nil }
        if let s = value as? String {
            return s
        }
        // Bool / Number / Array / Dictionary
        guard JSONSerialization.isValidJSONObject(value) else {
            if let n = value as? NSNumber {
                return n.stringValue
            }
            return String(describing: value)
        }
        guard let data = try? JSONSerialization.data(
            withJSONObject: value,
            options: [.sortedKeys]
        ),
            var encoded = String(data: data, encoding: .utf8)
        else {
            return String(describing: value)
        }
        // Foundation escapes `/` as `\/`; unescape for readable path summaries.
        encoded = encoded.replacingOccurrences(of: "\\/", with: "/")
        return encoded
    }
}

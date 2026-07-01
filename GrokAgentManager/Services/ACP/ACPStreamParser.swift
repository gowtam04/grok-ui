import Foundation

enum ACPParseResult: Equatable {
    case response(id: ACPJSONRPCID, rawData: Data)
    case error(id: ACPJSONRPCID, error: ACPRPCError)
    case request(id: ACPJSONRPCID, method: String, rawData: Data)
    case notification(method: String, notification: SessionUpdateNotification)
    case malformed(line: String)
    case ignored
}

struct ACPStreamParser {
    private let decoder = JSONDecoder()

    func parseLine(_ line: String) -> ACPParseResult {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .ignored }

        guard let data = trimmed.data(using: .utf8) else {
            return .malformed(line: line)
        }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .malformed(line: line)
        }

        if let method = object["method"] as? String, object["id"] == nil {
            return parseNotification(method: method, data: data, rawLine: line)
        }

        if let method = object["method"] as? String,
           let id = decodeID(from: object["id"]),
           object["result"] == nil,
           object["error"] == nil {
            return .request(id: id, method: method, rawData: data)
        }

        if object["id"] != nil {
            if let errorObject = object["error"] as? [String: Any],
               let code = errorObject["code"] as? Int,
               let message = errorObject["message"] as? String,
               let id = decodeID(from: object["id"]) {
                return .error(id: id, error: ACPRPCError(code: code, message: message))
            }

            if object["result"] != nil, let id = decodeID(from: object["id"]) {
                return parseResponse(id: id, data: data, rawLine: line)
            }
        }

        return .ignored
    }

    static func streamEvents(from notification: SessionUpdateNotification) -> [StreamEvent] {
        let update = notification.update

        switch update.sessionUpdate {
        case "agent_message_chunk":
            let chunk = update.resolvedChunkText
            guard !chunk.isEmpty else { return [] }
            return [.messageChunk(chunk)]
        case "agent_thought_chunk":
            let chunk = update.resolvedChunkText
            guard !chunk.isEmpty else { return [] }
            return [.thoughtChunk(chunk)]
        case "tool_call":
            return [.toolCall(toolCallPayload(from: update))]
        case "tool_call_update":
            return [.toolCallUpdate(toolCallUpdatePayload(from: update))]
        case "plan":
            return [.plan(planPayloads(from: update))]
        default:
            return []
        }
    }

    // MARK: - Payload mapping

    private static func toolCallPayload(from update: SessionUpdatePayload) -> ToolCallPayload {
        ToolCallPayload(
            grokToolCallId: update.toolCallId,
            toolName: update.tool ?? "tool",
            title: update.title,
            status: ACPStatusMapper.toolCallStatus(from: update.status),
            inputSummary: update.arguments,
            isSubagent: update.isSubagent ?? false
        )
    }

    private static func toolCallUpdatePayload(from update: SessionUpdatePayload) -> ToolCallUpdatePayload {
        ToolCallUpdatePayload(
            grokToolCallId: update.toolCallId,
            status: update.status.map { ACPStatusMapper.toolCallStatus(from: $0) },
            outputSummary: update.result,
            title: update.title
        )
    }

    private static func planPayloads(from update: SessionUpdatePayload) -> [PlanPayload] {
        if let items = update.items, !items.isEmpty {
            return items.enumerated().compactMap { index, item in
                let content = item.resolvedContent
                guard !content.isEmpty else { return nil }
                return PlanPayload(
                    content: content,
                    status: ACPStatusMapper.planItemStatus(from: item.status)
                )
            }
        }

        if let text = update.text?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty,
           let data = text.data(using: .utf8),
           let decodedItems = try? JSONDecoder().decode([ACPPlanItem].self, from: data) {
            return decodedItems.enumerated().compactMap { _, item in
                let content = item.resolvedContent
                guard !content.isEmpty else { return nil }
                return PlanPayload(
                    content: content,
                    status: ACPStatusMapper.planItemStatus(from: item.status)
                )
            }
        }

        if let text = update.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return [PlanPayload(content: text, status: .pending)]
        }

        return []
    }

    // MARK: - Private

    private func parseNotification(method: String, data: Data, rawLine: String) -> ACPParseResult {
        guard method == "session/update" else {
            return .ignored
        }

        do {
            let notification = try decoder.decode(ACPNotification.self, from: data)
            return .notification(method: notification.method, notification: notification.params)
        } catch {
            return .malformed(line: rawLine)
        }
    }

    private func parseResponse(id: ACPJSONRPCID, data: Data, rawLine: String) -> ACPParseResult {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["result"] != nil else {
            return .malformed(line: rawLine)
        }
        return .response(id: id, rawData: data)
    }

    private func decodeID(from value: Any?) -> ACPJSONRPCID? {
        if let intValue = value as? Int {
            return .int(intValue)
        }
        if let stringValue = value as? String {
            return .string(stringValue)
        }
        return nil
    }
}
import Foundation

enum ACPParseResult: Equatable {
    case response(id: ACPJSONRPCID, rawData: Data)
    case error(id: ACPJSONRPCID, error: ACPRPCError)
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
        switch notification.update.sessionUpdate {
        case "agent_message_chunk":
            return [.messageChunk(notification.update.text ?? "")]
        case "agent_thought_chunk":
            return [.thoughtChunk(notification.update.text ?? "")]
        case "tool_call":
            return [.toolCall]
        case "tool_call_update":
            return [.toolCallUpdate]
        case "plan":
            return [.plan]
        default:
            return []
        }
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
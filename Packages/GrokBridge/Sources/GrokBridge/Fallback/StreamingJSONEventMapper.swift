import Foundation
import GrokDomain

/// Pure mapper from headless `grok --output-format streaming-json` NDJSON lines to `StreamEvent`.
///
/// Observed wire shape (grok 0.2.93):
/// ```
/// {"type":"thought","data":"The"}
/// {"type":"text","data":"hi"}
/// {"type":"end","stopReason":"EndTurn","sessionId":"…","requestId":"…"}
/// ```
///
/// Does **not** emit `.turnStarted` (client/runtime responsibility). Never throws.
public enum StreamingJSONEventMapper {
    /// Map one stdout NDJSON line to a domain event.
    ///
    /// - Returns `nil` for blank/whitespace lines, non-JSON, missing `type`,
    ///   unknown `type`, or known types without a usable string `data` payload
    ///   (except `end`, which has no `data`).
    public static func mapLine(_ line: String) -> StreamEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        guard let type = object["type"] as? String else {
            return nil
        }

        switch type {
        case "text":
            guard let payload = object["data"] as? String else { return nil }
            return .agentMessageChunk(payload)
        case "thought":
            guard let payload = object["data"] as? String else { return nil }
            return .agentThoughtChunk(payload)
        case "end":
            return .turnComplete
        default:
            return nil
        }
    }
}

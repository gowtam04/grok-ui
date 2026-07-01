import Foundation

struct StreamingJSONParser {
    private var buffer = ""

    mutating func feed(_ chunk: String) -> [StreamEvent] {
        buffer.append(chunk)

        var events: [StreamEvent] = []

        while let newlineIndex = buffer.firstIndex(of: "\n") {
            let line = String(buffer[..<newlineIndex])
            buffer = String(buffer[buffer.index(after: newlineIndex)...])

            guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }

            events.append(contentsOf: parseLine(line))
        }

        return events
    }

    /// Parses any remaining buffered content when the stream ends without a trailing newline.
    mutating func flush() -> [StreamEvent] {
        let remaining = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        buffer = ""
        guard !remaining.isEmpty else { return [] }
        return parseLine(remaining)
    }

    private func parseLine(_ line: String) -> [StreamEvent] {
        guard let data = line.data(using: .utf8) else {
            return [.error(.malformedJSON(line: line))]
        }

        let object: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return [.error(.malformedJSON(line: line))]
            }
            object = parsed
        } catch {
            return [.error(.malformedJSON(line: line))]
        }

        if let sessionId = object["sessionId"] as? String, !sessionId.isEmpty {
            return [.sessionId(sessionId)]
        }

        guard let type = object["type"] as? String else {
            return []
        }

        switch type {
        case "text":
            let text = object["data"] as? String ?? ""
            return [.messageChunk(text)]
        case "thought":
            let thought = object["data"] as? String ?? ""
            return [.thoughtChunk(thought)]
        case "end":
            let stopReason = object["stopReason"] as? String
            return [.turnComplete(stopReason: stopReason)]
        case "sessionId":
            if let sessionId = object["data"] as? String, !sessionId.isEmpty {
                return [.sessionId(sessionId)]
            }
            return []
        default:
            return []
        }
    }
}
import Foundation
import Yams

enum AgentFileParserError: LocalizedError, Equatable {
    case missingFrontmatter
    case invalidFrontmatter(String)
    case missingName

    var errorDescription: String? {
        switch self {
        case .missingFrontmatter:
            return "Agent file must begin with YAML frontmatter delimited by ---."
        case .invalidFrontmatter(let detail):
            return "Invalid YAML frontmatter: \(detail)"
        case .missingName:
            return "Agent frontmatter must include a name field."
        }
    }
}

struct AgentFileParser {
    private static let knownKeys: Set<String> = [
        "name",
        "description",
        "model",
        "tools",
        "disallowedTools",
    ]

    static func parse(_ content: String) throws -> AgentFileDocument {
        let normalized = content.hasSuffix("\n") ? content : content + "\n"
        guard normalized.hasPrefix("---") else {
            throw AgentFileParserError.missingFrontmatter
        }

        let startIndex = normalized.index(normalized.startIndex, offsetBy: 3)
        guard let closingRange = normalized.range(of: "\n---", range: startIndex..<normalized.endIndex) else {
            throw AgentFileParserError.missingFrontmatter
        }

        let yamlBlock = String(normalized[startIndex..<closingRange.lowerBound])
            .trimmingCharacters(in: .newlines)

        let bodyStart = normalized.index(closingRange.upperBound, offsetBy: 0)
        var promptBody: String
        if bodyStart < normalized.endIndex {
            promptBody = String(normalized[bodyStart...])
        } else {
            promptBody = ""
        }

        while promptBody.first == "\n" {
            promptBody.removeFirst()
        }

        let frontmatter: [String: String]
        do {
            guard let parsed = try Yams.load(yaml: yamlBlock) as? [String: Any] else {
                throw AgentFileParserError.invalidFrontmatter("expected a mapping")
            }
            frontmatter = parsed.reduce(into: [:]) { result, entry in
                result[entry.key] = stringValue(from: entry.value)
            }
        } catch let error as AgentFileParserError {
            throw error
        } catch {
            throw AgentFileParserError.invalidFrontmatter(error.localizedDescription)
        }

        guard let name = frontmatter["name"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            throw AgentFileParserError.missingName
        }

        var rawFrontmatter = frontmatter
        rawFrontmatter.removeValue(forKey: "name")
        rawFrontmatter.removeValue(forKey: "description")
        rawFrontmatter.removeValue(forKey: "model")
        rawFrontmatter.removeValue(forKey: "tools")
        rawFrontmatter.removeValue(forKey: "disallowedTools")

        return AgentFileDocument(
            name: name,
            description: optionalString(frontmatter["description"]),
            model: optionalString(frontmatter["model"]),
            tools: optionalString(frontmatter["tools"]),
            disallowedTools: optionalString(frontmatter["disallowedTools"]),
            rawFrontmatter: rawFrontmatter,
            promptBody: promptBody
        )
    }

    static func serialize(_ document: AgentFileDocument) throws -> String {
        var frontmatter: [(String, String)] = [
            ("name", document.name),
        ]

        if let description = document.description?.trimmingCharacters(in: .whitespacesAndNewlines),
           !description.isEmpty {
            frontmatter.append(("description", description))
        }

        if let model = document.model?.trimmingCharacters(in: .whitespacesAndNewlines),
           !model.isEmpty {
            frontmatter.append(("model", model))
        }

        if let tools = document.tools?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tools.isEmpty {
            frontmatter.append(("tools", tools))
        }

        if let disallowedTools = document.disallowedTools?.trimmingCharacters(in: .whitespacesAndNewlines),
           !disallowedTools.isEmpty {
            frontmatter.append(("disallowedTools", disallowedTools))
        }

        let sortedExtraKeys = document.rawFrontmatter.keys.sorted()
        for key in sortedExtraKeys where !knownKeys.contains(key) {
            if let value = document.rawFrontmatter[key] {
                frontmatter.append((key, value))
            }
        }

        let yamlLines = frontmatter.map { key, value in
            "\(key): \(yamlScalar(value))"
        }

        let yamlBlock = yamlLines.joined(separator: "\n")
        return "---\n\(yamlBlock)\n---\n\(document.promptBody)"
    }

    // MARK: - Private

    private static func optionalString(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func stringValue(from value: Any) -> String {
        switch value {
        case let string as String:
            return string
        case let number as NSNumber:
            return number.stringValue
        case let bool as Bool:
            return bool ? "true" : "false"
        default:
            return String(describing: value)
        }
    }

    private static func yamlScalar(_ value: String) -> String {
        if value.isEmpty {
            return "\"\""
        }

        let needsQuotes = value.contains(where: { $0 == ":" || $0 == "#" || $0 == "\n" })
            || value.hasPrefix(" ")
            || value.hasSuffix(" ")

        if needsQuotes {
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }

        return value
    }
}
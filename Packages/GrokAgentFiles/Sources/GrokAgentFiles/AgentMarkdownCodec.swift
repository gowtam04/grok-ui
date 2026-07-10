import Foundation
import Yams

/// Structured view of an agent markdown file (frontmatter + body).
///
/// Does **not** include inventory-only fields (`source`, `filePath`,
/// `isEditable`, `parseError`) — those are filled by `AgentRepository`.
public struct AgentMarkdownDocument: Equatable, Sendable {
    public var name: String
    public var description: String?
    public var model: String?
    public var tools: String?
    public var disallowedTools: String?
    /// Unknown frontmatter keys preserved for round-trip (stringified values).
    public var extraFrontmatter: [String: String]
    public var promptBody: String

    public init(
        name: String,
        description: String?,
        model: String?,
        tools: String?,
        disallowedTools: String?,
        extraFrontmatter: [String: String],
        promptBody: String
    ) {
        self.name = name
        self.description = description
        self.model = model
        self.tools = tools
        self.disallowedTools = disallowedTools
        self.extraFrontmatter = extraFrontmatter
        self.promptBody = promptBody
    }
}

/// Parse / serialize agent markdown (`---` YAML frontmatter + body).
public enum AgentMarkdownCodec {
    private static let knownKeys: Set<String> = [
        "name",
        "description",
        "model",
        "tools",
        "disallowedTools",
        "disallowed_tools",
    ]

    /// Parse agent markdown into structured fields.
    ///
    /// - Requires a YAML frontmatter block delimited by `---` lines.
    /// - Body may be empty.
    /// - Known keys: name, description, model, tools, disallowedTools
    ///   (also accept snake_case `disallowed_tools` if present — map to
    ///   `disallowedTools`).
    /// - All other frontmatter keys → `extraFrontmatter` as strings.
    /// - Throws `AgentFilesError` on missing frontmatter / invalid YAML /
    ///   missing `name`.
    public static func decode(_ markdown: String) throws -> AgentMarkdownDocument {
        let (yamlText, body) = try splitFrontmatter(markdown)

        let loaded: Any?
        do {
            loaded = try Yams.load(yaml: yamlText)
        } catch {
            throw AgentFilesError.invalidYAML(String(describing: error))
        }

        // Empty frontmatter block is valid YAML null / empty.
        let map: [String: Any]
        if loaded == nil {
            map = [:]
        } else if let dict = loaded as? [String: Any] {
            map = dict
        } else {
            throw AgentFilesError.invalidYAML("Frontmatter must be a YAML mapping")
        }

        let nameValue = map["name"].flatMap(stringifyYAMLValue)
        guard let nameRaw = nameValue else {
            throw AgentFilesError.missingName
        }
        let name = nameRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw AgentFilesError.missingName
        }

        let description = optionalString(map["description"])
        let model = optionalString(map["model"])
        let tools = optionalString(map["tools"])
        let disallowedTools =
            optionalString(map["disallowedTools"])
            ?? optionalString(map["disallowed_tools"])

        var extras: [String: String] = [:]
        for (key, value) in map {
            guard !knownKeys.contains(key) else { continue }
            if let stringValue = stringifyYAMLValue(value) {
                extras[key] = stringValue
            }
        }

        return AgentMarkdownDocument(
            name: name,
            description: description,
            model: model,
            tools: tools,
            disallowedTools: disallowedTools,
            extraFrontmatter: extras,
            promptBody: body
        )
    }

    /// Serialize document to markdown with YAML frontmatter.
    ///
    /// - Emits known keys when non-nil; emits every `extraFrontmatter` entry.
    /// - Round-trip: `decode(encode(doc))` preserves name, known fields,
    ///   extras, and body (formatting of YAML may differ; semantic equality).
    public static func encode(_ document: AgentMarkdownDocument) throws -> String {
        var ordered: [(String, String)] = []
        ordered.append(("name", document.name))
        if let description = document.description {
            ordered.append(("description", description))
        }
        if let model = document.model {
            ordered.append(("model", model))
        }
        if let tools = document.tools {
            ordered.append(("tools", tools))
        }
        if let disallowedTools = document.disallowedTools {
            ordered.append(("disallowedTools", disallowedTools))
        }
        for key in document.extraFrontmatter.keys.sorted() {
            // Do not let extras shadow known keys on encode.
            guard !knownKeys.contains(key) else { continue }
            if let value = document.extraFrontmatter[key] {
                ordered.append((key, value))
            }
        }

        var mapping = Node.mapping([:])
        for (key, value) in ordered {
            mapping[Node.scalar(.init(key))] = Node.scalar(.init(value))
        }

        let yaml: String
        do {
            yaml = try Yams.serialize(node: Node(mapping))
        } catch {
            throw AgentFilesError.invalidYAML(String(describing: error))
        }

        // `serialize` typically ends with a trailing newline; keep a single `\n` before closing fence.
        let yamlBlock = yaml.hasSuffix("\n") ? yaml : yaml + "\n"
        let body = document.promptBody
        if body.isEmpty {
            return "---\n\(yamlBlock)---\n"
        }
        // Preserve body as-is after the closing fence + newline.
        if body.hasPrefix("\n") {
            return "---\n\(yamlBlock)---\(body)"
        }
        return "---\n\(yamlBlock)---\n\(body)"
    }

    // MARK: - Frontmatter split

    /// Splits markdown into YAML frontmatter text and body.
    private static func splitFrontmatter(_ markdown: String) throws -> (yaml: String, body: String) {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")

        guard normalized.hasPrefix("---") else {
            throw AgentFilesError.missingFrontmatter
        }

        // After the opening `---` there must be a newline (or EOF with no content).
        let afterFenceMarker = normalized.dropFirst(3)
        guard afterFenceMarker.hasPrefix("\n") else {
            // `---something` without newline is not a valid fence.
            throw AgentFilesError.missingFrontmatter
        }

        let afterOpen = afterFenceMarker.dropFirst() // drop the newline after ---

        // Closing fence: a line that is exactly `---` (optionally followed by more content).
        // Search for `\n---` at line boundary; also allow closing fence at start of remainder.
        if afterOpen.hasPrefix("---") {
            // Empty YAML block: ---\n---
            let afterClose = afterOpen.dropFirst(3)
            let body: String
            if afterClose.hasPrefix("\n") {
                body = String(afterClose.dropFirst())
            } else if afterClose.isEmpty {
                body = ""
            } else {
                throw AgentFilesError.missingFrontmatter
            }
            return ("", body)
        }

        guard let closeRange = afterOpen.range(of: "\n---") else {
            throw AgentFilesError.missingFrontmatter
        }

        let yaml = String(afterOpen[..<closeRange.lowerBound])
        let remainder = afterOpen[closeRange.upperBound...] // after `\n---`

        // Remainder may be empty, `\n...body`, or garbage without newline (invalid).
        if remainder.isEmpty {
            return (yaml, "")
        }
        if remainder.hasPrefix("\n") {
            return (yaml, String(remainder.dropFirst()))
        }
        // `---not-a-fence` mid-stream: treat as missing proper closing fence.
        throw AgentFilesError.missingFrontmatter
    }

    // MARK: - YAML value helpers

    private static func optionalString(_ value: Any?) -> String? {
        guard let value else { return nil }
        guard let string = stringifyYAMLValue(value) else { return nil }
        return string
    }

    /// Stringify a YAML scalar (and simple collections) for frontmatter fields.
    private static func stringifyYAMLValue(_ value: Any) -> String? {
        switch value {
        case let s as String:
            return s
        case let b as Bool:
            return b ? "true" : "false"
        case let i as Int:
            return String(i)
        case let i as Int64:
            return String(i)
        case let d as Double:
            // Prefer integer-looking doubles without trailing .0 when whole.
            if d.rounded() == d, d >= Double(Int.min), d <= Double(Int.max) {
                return String(Int(d))
            }
            return String(d)
        case let n as NSNumber:
            // Bool is bridged as NSNumber on Apple platforms; detect carefully.
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue ? "true" : "false"
            }
            return n.stringValue
        case let arr as [Any]:
            return arr.compactMap(stringifyYAMLValue).joined(separator: ",")
        case let dict as [String: Any]:
            // Nested maps: compact JSON-like fallback for round-trip as a string.
            // Prefer stable key order.
            let parts = dict.keys.sorted().compactMap { key -> String? in
                guard let v = dict[key], let s = stringifyYAMLValue(v) else { return nil }
                return "\(key): \(s)"
            }
            return parts.joined(separator: ", ")
        case is NSNull:
            return nil
        default:
            return String(describing: value)
        }
    }
}

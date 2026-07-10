import Foundation
import GrokDomain

/// Form validation + draft state for the agent editor.
@MainActor
@Observable
final class AgentEditorModel: Identifiable {
    let id = UUID()
    var name: String
    var descriptionText: String
    var model: String
    var tools: String
    var disallowedTools: String
    var promptBody: String
    var extraFrontmatter: [String: String]
    var showRawYAML = false
    var rawYAML: String = ""

    /// Original file path (rename detection).
    var filePath: String?
    var isEditable: Bool
    var isNew: Bool

    var nameError: String?
    var formError: String?

    init(profile: AgentProfile, isNew: Bool) {
        self.name = profile.name
        self.descriptionText = profile.description ?? ""
        self.model = profile.model ?? ""
        self.tools = profile.tools ?? ""
        self.disallowedTools = profile.disallowedTools ?? ""
        self.promptBody = profile.promptBody
        self.extraFrontmatter = profile.extraFrontmatter
        self.filePath = profile.filePath
        self.isEditable = profile.isEditable
        self.isNew = isNew
        self.rawYAML = Self.encodeFrontmatterPreview(from: profile)
    }

    var canSave: Bool {
        guard isEditable else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return nameError == nil
    }

    func validateName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            nameError = "Name is required"
            return
        }
        do {
            try AgentNameValidator.validate(trimmed)
            nameError = nil
        } catch {
            nameError = "Name can’t start with “.” or contain “/”"
        }
    }

    func makeProfile() -> AgentProfile {
        validateName()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return AgentProfile(
            name: trimmedName,
            description: optionalField(descriptionText),
            model: optionalField(model),
            tools: optionalField(tools),
            disallowedTools: optionalField(disallowedTools),
            extraFrontmatter: extraFrontmatter,
            promptBody: promptBody,
            source: .user,
            filePath: filePath,
            isEditable: true,
            parseError: nil
        )
    }

    private func optionalField(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func encodeFrontmatterPreview(from profile: AgentProfile) -> String {
        var lines: [String] = ["---", "name: \(profile.name)"]
        if let d = profile.description, !d.isEmpty { lines.append("description: \(d)") }
        if let m = profile.model, !m.isEmpty { lines.append("model: \(m)") }
        if let t = profile.tools, !t.isEmpty { lines.append("tools: \(t)") }
        if let d = profile.disallowedTools, !d.isEmpty { lines.append("disallowedTools: \(d)") }
        for key in profile.extraFrontmatter.keys.sorted() {
            if let value = profile.extraFrontmatter[key] {
                lines.append("\(key): \(value)")
            }
        }
        lines.append("---")
        return lines.joined(separator: "\n")
    }
}

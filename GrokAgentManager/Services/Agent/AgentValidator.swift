import Foundation

struct AgentValidationResult: Equatable {
    let isValid: Bool
    let errors: [String]

    static let valid = AgentValidationResult(isValid: true, errors: [])
}

struct AgentValidator {
    static let namePattern = #"^[a-zA-Z0-9][a-zA-Z0-9_-]*$"#

    func validate(
        _ document: AgentFileDocument,
        mode: ValidationMode,
        existingUserAgentNames: Set<String>,
        originalName: String? = nil
    ) -> AgentValidationResult {
        var errors: [String] = []

        let trimmedName = document.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            errors.append("Name is required.")
        } else if trimmedName.hasPrefix(".") {
            errors.append("Name cannot start with a dot.")
        } else if trimmedName.contains("/") {
            errors.append("Name cannot contain slashes.")
        } else if trimmedName.range(of: Self.namePattern, options: .regularExpression) == nil {
            errors.append("Name must start with a letter or number and contain only letters, numbers, underscores, or hyphens.")
        }

        switch mode {
        case .create:
            if existingUserAgentNames.contains(trimmedName) {
                errors.append("An agent named \"\(trimmedName)\" already exists.")
            }
        case .update:
            if let originalName,
               originalName != trimmedName,
               existingUserAgentNames.contains(trimmedName) {
                errors.append("An agent named \"\(trimmedName)\" already exists.")
            }
        }

        do {
            _ = try AgentFileParser.serialize(document)
        } catch {
            errors.append(error.localizedDescription)
        }

        return AgentValidationResult(isValid: errors.isEmpty, errors: errors)
    }

    func validateNameAvailable(_ name: String, existingUserAgentNames: Set<String>) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !existingUserAgentNames.contains(trimmed)
    }

    func suggestDuplicateName(from baseName: String, existingUserAgentNames: Set<String>) -> String {
        let trimmedBase = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstCandidate = "\(trimmedBase)-copy"
        if !existingUserAgentNames.contains(firstCandidate) {
            return firstCandidate
        }

        var suffix = 2
        while existingUserAgentNames.contains("\(trimmedBase)-copy-\(suffix)") {
            suffix += 1
        }
        return "\(trimmedBase)-copy-\(suffix)"
    }
}

enum ValidationMode: Equatable {
    case create
    case update
}
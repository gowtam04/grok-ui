import Foundation

/// Validates agent profile names for save/create.
///
/// Rules: non-empty after trim, no `/`, no leading `.` (checked on the trimmed name).
public enum AgentNameValidator {
    public static func validate(_ name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DomainError.invalidAgentName(name)
        }
        // Slash check on raw input is fine (`/` cannot hide only in whitespace).
        guard !name.contains("/") else {
            throw DomainError.invalidAgentName(name)
        }
        // Leading-dot must use the trimmed value so `"  .hidden"` is rejected.
        guard !trimmed.hasPrefix(".") else {
            throw DomainError.invalidAgentName(name)
        }
    }
}

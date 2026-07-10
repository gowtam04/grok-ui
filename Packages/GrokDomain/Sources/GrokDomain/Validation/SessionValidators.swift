import Foundation

/// Validates session titles (e.g. on rename).
///
/// Rule: non-empty after trim.
public enum SessionTitleValidator {
    public static func validate(_ title: String) throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DomainError.invalidSessionTitle(title)
        }
    }
}

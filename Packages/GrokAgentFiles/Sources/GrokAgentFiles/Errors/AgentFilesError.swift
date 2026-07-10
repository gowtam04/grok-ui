import Foundation

/// Errors for agent markdown codec and filesystem repository operations.
public enum AgentFilesError: Error, Equatable, Sendable {
    case missingFrontmatter
    case invalidYAML(String)
    case missingName
    case invalidName(String)
    case io(String)
    case duplicateName(String)
    case notFound(String)
}

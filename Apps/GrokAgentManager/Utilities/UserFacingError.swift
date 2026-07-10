import Foundation
import GrokAgentFiles
import GrokBridge
import GrokStorage

/// Humanized error for banners / toasts with optional recovery hint.
struct UserFacingError: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String
    var recoverySuggestion: String?

    init(title: String, message: String, recoverySuggestion: String? = nil) {
        self.title = title
        self.message = message
        self.recoverySuggestion = recoverySuggestion
    }

    static func from(_ error: Error) -> UserFacingError {
        if let bridge = error as? BridgeError {
            return bridge.userFacing
        }
        if let storage = error as? StorageError {
            return storage.userFacing
        }
        if let agents = error as? AgentFilesError {
            return agents.userFacing
        }
        return UserFacingError(
            title: "Something went wrong",
            message: error.localizedDescription
        )
    }
}

extension StorageError {
    var userFacing: UserFacingError {
        switch self {
        case .notFound:
            return UserFacingError(title: "Session not found", message: "It may have been deleted.")
        case .corrupt(let version):
            return UserFacingError(
                title: "Session unreadable",
                message: version.map { "Unsupported version \($0)." } ?? "The session file is corrupt."
            )
        case .io(let detail):
            return UserFacingError(title: "Storage error", message: detail)
        case .invalidTitle(let title):
            return UserFacingError(title: "Invalid title", message: "“\(title)” is not a valid session name.")
        }
    }
}

extension AgentFilesError {
    var userFacing: UserFacingError {
        switch self {
        case .missingFrontmatter:
            return UserFacingError(title: "Invalid agent file", message: "YAML frontmatter is required.")
        case .invalidYAML(let detail):
            return UserFacingError(title: "Invalid YAML", message: detail)
        case .missingName:
            return UserFacingError(title: "Name required", message: "Agent name can’t be empty.")
        case .invalidName(let name):
            return UserFacingError(title: "Invalid name", message: "“\(name)” is not a valid agent name.")
        case .io(let detail):
            return UserFacingError(title: "Agent file error", message: detail)
        case .duplicateName(let name):
            return UserFacingError(title: "Name in use", message: "An agent named “\(name)” already exists.")
        case .notFound(let name):
            return UserFacingError(title: "Agent not found", message: "No user agent named “\(name)”.")
        }
    }
}

extension BridgeError {
    var userFacing: UserFacingError {
        switch self {
        case .binaryNotFound:
            return UserFacingError(
                title: "Grok not found",
                message: "Could not locate a valid grok binary on this Mac.",
                recoverySuggestion: "Install grok or configure the path in Settings."
            )
        case .binaryMissing(let path):
            return UserFacingError(
                title: "Grok missing",
                message: "No file at \(path)."
            )
        case .binaryNotExecutable(let path):
            return UserFacingError(
                title: "Grok not executable",
                message: "Found \(path) but it is not executable."
            )
        case .versionCheckFailed(let path, let detail):
            return UserFacingError(
                title: "Invalid grok binary",
                message: "Version check failed for \(path): \(detail)"
            )
        case .processFailed(let detail):
            return UserFacingError(
                title: "Process failed",
                message: detail
            )
        case .inspectFailed(let detail):
            return UserFacingError(
                title: "Inspect failed",
                message: detail,
                recoverySuggestion: "Check that grok is installed and the agent path is readable."
            )
        case .busy:
            return UserFacingError(
                title: "Still streaming",
                message: "Wait for the current response to finish."
            )
        }
    }
}

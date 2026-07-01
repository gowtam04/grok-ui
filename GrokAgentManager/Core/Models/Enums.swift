import Foundation

enum MessageRole: String, Codable, Equatable {
    case user
    case assistant
    case system
}

enum SessionRuntimeState: String, Codable, Equatable {
    case draft
    case active
    case streaming
    case idle
    case error
    case archived
}

enum ToolCallStatus: String, Codable, Equatable {
    case pending
    case running
    case completed
    case error
}

enum PlanItemStatus: String, Codable, Equatable {
    case pending
    case in_progress
    case completed
    case cancelled
}

enum GrokIntegrationError: Equatable {
    case malformedJSON(line: String)
    case connectionFailed(String)
}

enum SessionCoordinatorError: Equatable, Error {
    case noActiveSession
    case grokSessionNotAttached
    case invalidDefaultWorkingDirectory(path: String)
    case agentNotFound(name: String)
}

enum ChatBanner: Equatable {
    case grokNotFound
    case notAuthenticated
    case error(String)
    case resumeFailed(String)
    case connectionLost(String)
}

enum GrokConnectionTestStatus: Equatable {
    case idle
    case testing
    case succeeded
    case failed
}

enum AgentSource: String, Codable, Equatable, CaseIterable {
    case user
    case project
    case builtin
    case plugin

    var displayName: String {
        switch self {
        case .user:
            return "User"
        case .project:
            return "Project"
        case .builtin:
            return "Built-in"
        case .plugin:
            return "Plugin"
        }
    }
}
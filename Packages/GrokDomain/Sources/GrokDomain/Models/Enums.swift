import Foundation

// MARK: - Session

public enum SessionStatus: String, Codable, Equatable, Sendable, CaseIterable {
    case draft
    case active
    case streaming
    case idle
    case error
    case archived
}

// MARK: - Message

public enum MessageRole: String, Codable, Equatable, Sendable, CaseIterable {
    case user
    case assistant
    case system
}

// MARK: - Tool call

public enum ToolCallStatus: String, Codable, Equatable, Sendable, CaseIterable {
    case pending
    case running
    case complete
    case error
}

// MARK: - Plan

public enum PlanItemStatus: String, Codable, Equatable, Sendable, CaseIterable {
    case pending
    case inProgress = "in_progress"
    case completed
    case cancelled
}

// MARK: - Agent

public enum AgentSource: String, Codable, Equatable, Sendable, CaseIterable {
    case user
    case project
    case builtIn
}

// MARK: - Auth

public enum AuthStatus: String, Codable, Equatable, Sendable, CaseIterable {
    case checking
    case authenticated
    case notAuthenticated
    case error
}

// MARK: - Transport

public enum TransportKind: String, Codable, Equatable, Sendable, CaseIterable {
    case acp
    case streamingJson
}

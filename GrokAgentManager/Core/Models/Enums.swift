import Foundation

enum MessageRole: Equatable {
    case user
    case assistant
    case system
}

enum GrokIntegrationError: Equatable {
    case malformedJSON(line: String)
    case connectionFailed(String)
}

enum SessionCoordinatorError: Equatable, Error {
    case noActiveSession
}

enum ChatBanner: Equatable {
    case grokNotFound
    case error(String)
}
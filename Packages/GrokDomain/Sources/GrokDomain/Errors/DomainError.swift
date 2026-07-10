import Foundation

/// Domain-level errors (validation and illegal state transitions).
public enum DomainError: Error, Equatable, Sendable {
    case invalidTransition(from: SessionStatus, to: SessionStatus)
    case invalidAgentName(String)
    case invalidSessionTitle(String)
    case validationFailed(String)
}

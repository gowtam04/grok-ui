import Foundation

/// Pure transition rules for `SessionStatus`.
///
/// Matrix (✓ allowed, ✗ illegal; self-transitions always illegal):
///
/// | from \ to | draft | active | streaming | idle | error | archived |
/// |-----------|-------|--------|-----------|------|-------|----------|
/// | draft     | ✗     | ✓      | ✓         | ✗    | ✗     | ✓        |
/// | active    | ✗     | ✗      | ✓         | ✓    | ✓     | ✓        |
/// | streaming | ✗     | ✗      | ✗         | ✓    | ✓     | ✗        |
/// | idle      | ✗     | ✓      | ✓         | ✗    | ✓     | ✓        |
/// | error     | ✗     | ✓      | ✓         | ✓    | ✗     | ✓        |
/// | archived  | ✗     | ✗      | ✗         | ✗    | ✗     | ✗        |
public enum SessionStateMachine {
    public static func canTransition(from: SessionStatus, to: SessionStatus) -> Bool {
        if from == to { return false }

        switch from {
        case .draft:
            switch to {
            case .active, .streaming, .archived:
                return true
            case .draft, .idle, .error:
                return false
            }
        case .active:
            switch to {
            case .streaming, .idle, .error, .archived:
                return true
            case .draft, .active:
                return false
            }
        case .streaming:
            switch to {
            case .idle, .error:
                return true
            case .draft, .active, .streaming, .archived:
                return false
            }
        case .idle:
            switch to {
            case .active, .streaming, .error, .archived:
                return true
            case .draft, .idle:
                return false
            }
        case .error:
            switch to {
            case .active, .streaming, .idle, .archived:
                return true
            case .draft, .error:
                return false
            }
        case .archived:
            return false
        }
    }

    public static func transition(from: SessionStatus, to: SessionStatus) throws -> SessionStatus {
        guard canTransition(from: from, to: to) else {
            throw DomainError.invalidTransition(from: from, to: to)
        }
        return to
    }
}

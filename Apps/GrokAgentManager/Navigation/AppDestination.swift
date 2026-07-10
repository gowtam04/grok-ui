import Foundation

/// Top-level sidebar destinations for the three-pane shell.
enum AppDestination: String, Hashable, CaseIterable, Identifiable {
    case sessions
    case agents
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sessions: return "Sessions"
        case .agents: return "Agents"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .sessions: return "bubble.left.and.bubble.right"
        case .agents: return "person.3"
        case .settings: return "gearshape"
        }
    }
}

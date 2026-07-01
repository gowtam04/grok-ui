import Foundation
import Observation

enum SidebarItem: String, CaseIterable, Equatable, Hashable {
    case sessions, agents, settings
}

enum AuthState: Equatable {
    case unknown
    case checking
    case authenticated(grokVersion: String)
    case notAuthenticated
    case error(String)
}

@Observable
final class AppState {
    var selectedSidebarItem: SidebarItem = .sessions
    var selectedSessionID: UUID?
    var authState: AuthState = .unknown
    var showOnboarding: Bool = false
    var grokFound: Bool = false
    var resolvedGrokPath: URL?
    var grokVersion: String?
    var sidebarSearchQuery = ""
    var isSidebarSearchExpanded = false
    var expandedProjectPaths: Set<String> = []
}
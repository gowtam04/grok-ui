import SwiftUI

enum ContentRoute: Equatable {
    case chat, agents, settings

    static func route(for item: SidebarItem) -> ContentRoute {
        switch item {
        case .sessions:
            return .chat
        case .agents:
            return .agents
        case .settings:
            return .settings
        }
    }
}

struct ContentRouterView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            switch ContentRoute.route(for: appState.selectedSidebarItem) {
            case .chat:
                ChatView()
            case .agents:
                AgentsPlaceholderView()
            case .settings:
                SettingsPlaceholderView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColors.background)
    }
}
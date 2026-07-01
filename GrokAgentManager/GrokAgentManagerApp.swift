import SwiftUI

@main
struct GrokAgentManagerApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainWindowView()
                .environment(appState)
            // Phase 4: inject SwiftData modelContainer from PersistenceController
            // Phase 8: run initial GrokAuthService.checkAuth() and mirror into appState.authState
        }
        .defaultSize(width: 1200, height: 800)
    }
}
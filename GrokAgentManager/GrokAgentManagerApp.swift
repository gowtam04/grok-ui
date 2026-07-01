import SwiftUI

@main
struct GrokAgentManagerApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainWindowView()
                .environment(appState)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1200, height: 800)
    }
}
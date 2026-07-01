import SwiftUI

@main
struct GrokAgentManagerApp: App {
    @State private var appState = AppState()
    @State private var settingsStore = SettingsStore()

    var body: some Scene {
        WindowGroup {
            MainWindowView()
                .environment(appState)
                .environment(settingsStore)
                .task {
                    await resolveGrokOnLaunch()
                }
            // Phase 4: inject SwiftData modelContainer from PersistenceController
            // Phase 8: run initial GrokAuthService.checkAuth() and mirror into appState.authState
        }
        .defaultSize(width: 1200, height: 800)
    }

    @MainActor
    private func resolveGrokOnLaunch() async {
        let resolver = GrokPathResolver(debugLogging: settingsStore.settings.debugLogging)
        let configuredPath = settingsStore.settings.grokPath.nilIfBlank

        guard let resolvedURL = await resolver.resolve(configuredPath: configuredPath) else {
            appState.grokFound = false
            appState.resolvedGrokPath = nil
            appState.grokVersion = nil
            return
        }

        do {
            let version = try await resolver.validate(at: resolvedURL)
            appState.resolvedGrokPath = resolvedURL
            appState.grokFound = true
            appState.grokVersion = version
        } catch {
            appState.grokFound = false
            appState.resolvedGrokPath = nil
            appState.grokVersion = nil
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
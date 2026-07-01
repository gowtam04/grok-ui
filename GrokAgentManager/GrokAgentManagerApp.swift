import SwiftData
import SwiftUI

@main
struct GrokAgentManagerApp: App {
    @State private var appState = AppState()
    @State private var settingsStore = SettingsStore()
    @State private var authService = GrokAuthService(grokURL: nil)
    private let modelContainer = PersistenceController.shared
    @State private var sessionStore: SessionStore
    @State private var agentStore = AgentStore()
    @State private var runtimeCoordinator: AppRuntimeCoordinator

    init() {
        let container = PersistenceController.shared
        let store = SessionStore(modelContext: container.mainContext)
        _sessionStore = State(initialValue: store)
        _runtimeCoordinator = State(initialValue: AppRuntimeCoordinator(sessionStore: store))
    }

    var body: some Scene {
        WindowGroup {
            AppRootView(
                runtimeCoordinator: runtimeCoordinator,
                appState: appState,
                settingsStore: settingsStore,
                sessionStore: sessionStore,
                agentStore: agentStore,
                authService: authService,
                modelContainer: modelContainer,
                resolveGrokOnLaunch: resolveGrokOnLaunch
            )
        }
        .defaultSize(width: 1200, height: 800)
    }

    @MainActor
    private func resolveGrokOnLaunch() async {
        if !settingsStore.settings.hasCompletedSetup {
            appState.showOnboarding = true
        }

        let resolver = GrokPathResolver(debugLogging: settingsStore.settings.debugLogging)
        let configuredPath = settingsStore.settings.grokPath.nilIfBlank

        guard let resolvedURL = await resolver.resolve(configuredPath: configuredPath) else {
            appState.grokFound = false
            appState.resolvedGrokPath = nil
            appState.grokVersion = nil
            agentStore.grokURL = nil
            await authService.setGrokURL(nil)
            runtimeCoordinator.markGrokUnavailable(
                appState: appState,
                message: "Grok CLI not found."
            )
            return
        }

        do {
            let version = try await resolver.validate(at: resolvedURL)
            await runtimeCoordinator.applyGrokResolved(
                url: resolvedURL,
                version: version,
                settingsStore: settingsStore,
                appState: appState,
                agentStore: agentStore,
                authService: authService
            )
            if !appState.showOnboarding {
                await runtimeCoordinator.restoreOrCreateSessionIfNeeded(
                    settingsStore: settingsStore,
                    appState: appState
                )
            }
        } catch {
            appState.grokFound = false
            appState.resolvedGrokPath = nil
            appState.grokVersion = nil
            agentStore.grokURL = nil
            await authService.setGrokURL(nil)
            runtimeCoordinator.markGrokUnavailable(
                appState: appState,
                message: "Grok CLI validation failed."
            )
        }
    }
}

private struct AppRootView: View {
    let runtimeCoordinator: AppRuntimeCoordinator
    let appState: AppState
    let settingsStore: SettingsStore
    let sessionStore: SessionStore
    let agentStore: AgentStore
    let authService: GrokAuthService
    let modelContainer: ModelContainer
    let resolveGrokOnLaunch: @MainActor () async -> Void

    var body: some View {
        ZStack {
            MainWindowView()
                .environment(appState)
                .environment(settingsStore)
                .environment(sessionStore)
                .environment(agentStore)
                .environment(runtimeCoordinator)
                .environment(runtimeCoordinator.sessionDependencies.chatViewModel)
                .environment(runtimeCoordinator.sessionDependencies.sessionCoordinator)
                .environment(runtimeCoordinator.sessionDependencies.permissionHandler)
                .environment(\.grokAuthService, authService)
                .modelContainer(modelContainer)

            LaunchTaskView(action: resolveGrokOnLaunch)
        }
    }
}

/// Runs launch resolution once without being cancelled when `sessionEpoch` rebuilds the window tree.
private struct LaunchTaskView: View {
    let action: @MainActor () async -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task {
                await action()
            }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
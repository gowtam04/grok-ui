import SwiftData
import SwiftUI

@main
struct GrokAgentManagerApp: App {
    @State private var appState = AppState()
    @State private var settingsStore = SettingsStore()
    private let modelContainer = PersistenceController.shared
    @State private var sessionStore: SessionStore
    @State private var agentStore = AgentStore()
    @State private var sessionDependencies: SessionDependencies

    init() {
        let container = PersistenceController.shared
        let store = SessionStore(modelContext: container.mainContext)
        _sessionStore = State(initialValue: store)
        _sessionDependencies = State(
            initialValue: SessionDependencies.makeUnavailable(sessionStore: store)
        )
    }

    var body: some Scene {
        WindowGroup {
            MainWindowView()
                .environment(appState)
                .environment(settingsStore)
                .environment(sessionStore)
                .environment(agentStore)
                .environment(sessionDependencies.chatViewModel)
                .environment(sessionDependencies.sessionCoordinator)
                .modelContainer(modelContainer)
                .task {
                    await resolveGrokOnLaunch()
                }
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
            agentStore.grokURL = nil
            sessionDependencies = SessionDependencies.makeUnavailable(sessionStore: sessionStore)
            return
        }

        do {
            let version = try await resolver.validate(at: resolvedURL)
            appState.resolvedGrokPath = resolvedURL
            appState.grokFound = true
            appState.grokVersion = version
            agentStore.grokURL = resolvedURL
            sessionDependencies = await SessionDependencies.make(
                grokFound: true,
                grokURL: resolvedURL,
                settings: settingsStore.settings,
                sessionStore: sessionStore
            )
            await restoreOrCreateSessionIfNeeded()
        } catch {
            appState.grokFound = false
            appState.resolvedGrokPath = nil
            appState.grokVersion = nil
            agentStore.grokURL = nil
            sessionDependencies = SessionDependencies.makeUnavailable(sessionStore: sessionStore)
        }
    }

    @MainActor
    private func restoreOrCreateSessionIfNeeded() async {
        guard appState.grokFound else { return }

        do {
            let sessions = try sessionStore.fetchAll()
            if let latest = sessions.first {
                try await sessionDependencies.sessionCoordinator.selectSession(latest)
                appState.selectedSidebarItem = .sessions
                appState.selectedSessionID = latest.id
                return
            }

            let defaultCwdPath = settingsStore.settings.defaultCwd
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: defaultCwdPath, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return
            }

            let cwdURL = URL(fileURLWithPath: defaultCwdPath, isDirectory: true)
            try await sessionDependencies.sessionCoordinator.createNewSession(
                cwd: cwdURL,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
            appState.selectedSidebarItem = .sessions
            appState.selectedSessionID = sessionDependencies.sessionCoordinator.activeSession?.id
        } catch {
            sessionDependencies.chatViewModel.showError(from: error)
        }
    }
}

@MainActor
private struct SessionDependencies {
    let chatViewModel: ChatViewModel
    let sessionCoordinator: SessionCoordinator

    static func makeUnavailable(sessionStore: SessionStore) -> SessionDependencies {
        let chatViewModel = ChatViewModel(grokAvailable: false, cwd: nil)
        let sessionCoordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: sessionStore,
            transport: UnavailableTransport()
        )
        return SessionDependencies(
            chatViewModel: chatViewModel,
            sessionCoordinator: sessionCoordinator
        )
    }

    static func make(
        grokFound: Bool,
        grokURL: URL?,
        settings: AppSettings,
        sessionStore: SessionStore
    ) async -> SessionDependencies {
        let chatViewModel = ChatViewModel(grokAvailable: grokFound, cwd: nil)

        let transport: SessionTransport
        if let grokURL {
            transport = await SessionCoordinator.makeTransport(grokURL: grokURL, settings: settings)
        } else {
            transport = UnavailableTransport()
        }

        let sessionCoordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: sessionStore,
            transport: transport,
            debugLogging: settings.debugLogging
        )

        return SessionDependencies(
            chatViewModel: chatViewModel,
            sessionCoordinator: sessionCoordinator
        )
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
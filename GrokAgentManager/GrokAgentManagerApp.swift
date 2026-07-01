import SwiftUI

@main
struct GrokAgentManagerApp: App {
    @State private var appState = AppState()
    @State private var settingsStore = SettingsStore()
    @State private var sessionDependencies = SessionDependencies.make(
        grokFound: false,
        grokURL: nil,
        settings: .defaults
    )

    var body: some Scene {
        WindowGroup {
            MainWindowView()
                .environment(appState)
                .environment(settingsStore)
                .environment(sessionDependencies.chatViewModel)
                .environment(sessionDependencies.sessionCoordinator)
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
            sessionDependencies = SessionDependencies.make(
                grokFound: false,
                grokURL: nil,
                settings: settingsStore.settings
            )
            return
        }

        do {
            let version = try await resolver.validate(at: resolvedURL)
            appState.resolvedGrokPath = resolvedURL
            appState.grokFound = true
            appState.grokVersion = version
            sessionDependencies = SessionDependencies.make(
                grokFound: true,
                grokURL: resolvedURL,
                settings: settingsStore.settings
            )
            await autoCreateSessionIfNeeded()
        } catch {
            appState.grokFound = false
            appState.resolvedGrokPath = nil
            appState.grokVersion = nil
            sessionDependencies = SessionDependencies.make(
                grokFound: false,
                grokURL: nil,
                settings: settingsStore.settings
            )
        }
    }

    @MainActor
    private func autoCreateSessionIfNeeded() async {
        guard appState.grokFound else { return }

        let defaultCwdPath = settingsStore.settings.defaultCwd
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: defaultCwdPath, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return
        }

        let cwdURL = URL(fileURLWithPath: defaultCwdPath, isDirectory: true)

        do {
            try await sessionDependencies.sessionCoordinator.createNewSession(
                cwd: cwdURL,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
        } catch {
            sessionDependencies.chatViewModel.showError(from: error)
        }
    }
}

@MainActor
private struct SessionDependencies {
    let chatViewModel: ChatViewModel
    let sessionCoordinator: SessionCoordinator

    static func make(grokFound: Bool, grokURL: URL?, settings: AppSettings) -> SessionDependencies {
        let chatViewModel = ChatViewModel(grokAvailable: grokFound, cwd: nil)

        let transport: SessionTransport
        if let grokURL {
            transport = HeadlessTransport(
                grokURL: grokURL,
                autoApprove: settings.autoApprove,
                debugLogging: settings.debugLogging
            )
        } else {
            transport = UnavailableTransport()
        }

        let sessionCoordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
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
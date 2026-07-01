import Foundation
import Observation
import SwiftUI

/// Centralizes session runtime wiring when grok is resolved and auth state changes.
@MainActor
@Observable
final class AppRuntimeCoordinator {
    private(set) var sessionDependencies: SessionDependencies
    private(set) var sessionEpoch = 0
    private let sessionStore: SessionStore
    private var lastForegroundAuthCheck: Date?

    static let foregroundAuthDebounceSeconds: TimeInterval = 2

    init(sessionStore: SessionStore) {
        self.sessionStore = sessionStore
        self.sessionDependencies = SessionDependencies.makeUnavailable(sessionStore: sessionStore)
    }

    func markGrokUnavailable(appState: AppState, message: String) {
        mirrorAuthState(.error(message), appState: appState)
        replaceSessionDependencies(
            SessionDependencies.makeUnavailable(sessionStore: sessionStore)
        )
    }

    func applyGrokResolved(
        url: URL?,
        version: String?,
        settingsStore: SettingsStore,
        appState: AppState,
        agentStore: AgentStore,
        authService: GrokAuthService
    ) async {
        let priorActiveSessionID = sessionDependencies.sessionCoordinator.activeSession?.id
        let sameGrokURL = appState.grokFound && appState.resolvedGrokPath == url

        appState.resolvedGrokPath = url
        appState.grokFound = url != nil
        appState.grokVersion = version
        agentStore.grokURL = url
        await authService.setGrokURL(url)

        guard let url else {
            mirrorAuthState(.error("Grok CLI is not configured."), appState: appState)
            replaceSessionDependencies(
                SessionDependencies.makeUnavailable(sessionStore: sessionStore)
            )
            return
        }

        if sameGrokURL {
            sessionDependencies.syncSettings(settingsStore.settings)
            await runAuthCheck(authService: authService, appState: appState)
            return
        }

        replaceSessionDependencies(
            await SessionDependencies.make(
                grokFound: true,
                grokURL: url,
                settings: settingsStore.settings,
                sessionStore: sessionStore
            )
        )
        sessionDependencies.syncSettings(settingsStore.settings)
        await runAuthCheck(authService: authService, appState: appState)

        let sessionIDToRestore = appState.selectedSessionID ?? priorActiveSessionID
        if let sessionIDToRestore,
           let session = try? sessionStore.fetch(id: sessionIDToRestore) {
            do {
                try await sessionDependencies.sessionCoordinator.selectSession(session)
                appState.selectedSessionID = session.id
            } catch {
                sessionDependencies.chatViewModel.showError(from: error)
            }
        }
    }

    private func replaceSessionDependencies(_ dependencies: SessionDependencies) {
        sessionDependencies = dependencies
        sessionEpoch += 1
    }

    func createNewSession(settingsStore: SettingsStore, appState: AppState) async {
        let cwdURL = URL(fileURLWithPath: settingsStore.settings.defaultCwd, isDirectory: true)
        await createNewSession(cwd: cwdURL, settingsStore: settingsStore, appState: appState)
    }

    func createNewSession(cwd: URL, settingsStore: SettingsStore, appState: AppState) async {
        guard appState.grokFound else { return }

        let cwdPath = cwd.path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cwdPath, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            sessionDependencies.chatViewModel.showError(
                from: SessionCoordinatorError.invalidDefaultWorkingDirectory(path: cwdPath)
            )
            return
        }

        do {
            try await sessionDependencies.sessionCoordinator.createNewSession(
                cwd: cwd,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
            appState.selectedSidebarItem = .sessions
            appState.selectedSessionID = sessionDependencies.sessionCoordinator.activeSession?.id
        } catch {
            sessionDependencies.chatViewModel.showError(from: error)
        }
    }

    func mirrorAuthState(_ state: AuthState, appState: AppState) {
        appState.authState = state

        let isAuthenticated: Bool
        let isChecking: Bool
        switch state {
        case .authenticated:
            isAuthenticated = true
            isChecking = false
        case .checking:
            isAuthenticated = false
            isChecking = true
        default:
            isAuthenticated = false
            isChecking = false
        }

        sessionDependencies.chatViewModel.updateAuth(
            isAuthenticated: isAuthenticated,
            isChecking: isChecking
        )
    }

    func runAuthCheck(authService: GrokAuthService, appState: AppState) async {
        mirrorAuthState(.checking, appState: appState)
        let state = await authService.checkAuth()
        mirrorAuthState(state, appState: appState)
    }

    func refreshAuthOnForegroundIfNeeded(
        authService: GrokAuthService,
        appState: AppState
    ) async {
        guard appState.grokFound else { return }

        let now = Date()
        if let lastForegroundAuthCheck,
           now.timeIntervalSince(lastForegroundAuthCheck) < Self.foregroundAuthDebounceSeconds {
            return
        }
        lastForegroundAuthCheck = now
        await runAuthCheck(authService: authService, appState: appState)
    }

    func restoreOrCreateSessionIfNeeded(
        settingsStore: SettingsStore,
        appState: AppState
    ) async {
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

enum AppRuntimeCoordinatorEnvironment {
    struct Key: EnvironmentKey {
        static let defaultValue: AppRuntimeCoordinator? = nil
    }
}

extension EnvironmentValues {
    var appRuntimeCoordinator: AppRuntimeCoordinator? {
        get { self[AppRuntimeCoordinatorEnvironment.Key.self] }
        set { self[AppRuntimeCoordinatorEnvironment.Key.self] = newValue }
    }
}
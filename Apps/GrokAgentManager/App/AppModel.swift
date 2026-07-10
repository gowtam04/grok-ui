import Foundation
import SwiftUI
import GrokDomain

/// Top-level app state: services, chat, sessions, agents, settings, auth, banners.
@MainActor
@Observable
final class AppModel {
    let services: AppServices
    var chat: ChatSessionModel
    var sessions: SessionListModel
    var agents: AgentsModel
    var settingsModel: SettingsModel
    var setupWizard: SetupWizardModel

    /// Selected sidebar destination (three-pane shell).
    var destination: AppDestination = .sessions

    /// Non-blocking status (e.g. transport warning).
    var banner: String?
    /// Dismissible error toast.
    var toast: UserFacingError?

    /// Global auth snapshot (banner + settings).
    var authSnapshot: AuthSnapshot = AuthSnapshot(
        status: .checking,
        detailMessage: nil,
        checkedAt: Date(),
        usernameOrHint: nil
    )

    /// First-run wizard presentation.
    var showSetupWizard: Bool

    /// Suppress re-entrant session selection while loading.
    private var isSwitchingSession = false

    init(services: AppServices? = nil) {
        let resolved = services ?? AppServices()
        self.services = resolved
        self.chat = ChatSessionModel(services: resolved)
        self.sessions = SessionListModel(services: resolved)
        self.agents = AgentsModel(services: resolved)
        self.settingsModel = SettingsModel(services: resolved)
        self.setupWizard = SetupWizardModel(services: resolved)
        self.showSetupWizard = !resolved.settings.setupCompleted

        self.chat.onBanner = { [weak self] message in
            self?.banner = message
        }
        self.chat.onToast = { [weak self] error in
            self?.toast = error
        }
        self.chat.onSessionMutated = { [weak self] session in
            self?.sessions.noteSaved(session)
        }
    }

    // MARK: - Launch

    func bootstrap() async {
        await sessions.refresh()
        await refreshAuth()
        await agents.refresh(projectCwd: chat.cwd)
        chat.availableAgents = agents.agents

        if let first = sessions.sortedSessions.first {
            await selectSession(id: first.id)
        } else if sessions.isEmpty {
            await createSession()
        }

        // Soft path resolve for banners.
        do {
            _ = try await services.resolveGrokPath()
        } catch {
            if banner == nil {
                banner = "Grok CLI not found. Configure the path in Settings."
            }
        }

        updateAuthBanner()
    }

    // MARK: - Auth

    func refreshAuth() async {
        authSnapshot = await services.checkAuth()
        settingsModel.authSnapshot = authSnapshot
        updateAuthBanner()
    }

    func signIn() async {
        guard let path = await services.currentGrokPath() else {
            toast = UserFacingError(
                title: "Grok not found",
                message: "Configure the grok binary path before signing in.",
                recoverySuggestion: "Open Settings to set the path."
            )
            destination = .settings
            return
        }
        do {
            try await services.makeAuthService(grokPath: path).login()
            await refreshAuth()
        } catch {
            toast = UserFacingError.from(error)
            await refreshAuth()
        }
    }

    /// Known-unauthenticated state should block the composer (soft gate).
    var isChatBlockedByAuth: Bool {
        authSnapshot.status == .notAuthenticated
    }

    /// Effective send gate: draft/cwd/streaming plus auth when known.
    var canSendChat: Bool {
        chat.canSend && !isChatBlockedByAuth
    }

    private func updateAuthBanner() {
        // Prefer crash-recovery / process banners over auth copy.
        if chat.needsRestart { return }

        switch authSnapshot.status {
        case .notAuthenticated:
            banner = "Sign in to Grok to start chatting."
        case .error:
            if let detail = authSnapshot.detailMessage {
                banner = detail
            }
        case .authenticated:
            if banner == "Sign in to Grok to start chatting."
                || banner == "Grok CLI not found. Configure the path in Settings."
            {
                // Keep path banner if still relevant; clear pure auth banner.
                banner = nil
            }
        case .checking:
            break
        }
    }

    // MARK: - Sessions

    func createSession(agentName: String? = nil) async {
        await services.sessionCoordinator.stop()
        let session = await sessions.createSession(preselectedAgent: agentName)
        chat.load(session: session)
        chat.applyDefaultsFromSettings()
        if let agentName {
            chat.agentName = agentName
        }
        sessions.selectedSessionId = session.id
        destination = .sessions
        chat.scheduleSave(immediate: true)
    }

    func selectSession(id: UUID) async {
        guard !isSwitchingSession else { return }
        guard sessions.selectedSessionId != id || chat.sessionId != id else { return }
        isSwitchingSession = true
        defer { isSwitchingSession = false }

        // Persist current chat before switch.
        chat.scheduleSave(immediate: true)

        await services.sessionCoordinator.stop()

        do {
            let session = try await sessions.loadSession(id: id)
            chat.load(session: session)
            sessions.selectedSessionId = id
            if chat.isResumedHistory {
                banner = "History restored · new agent context"
            }
        } catch {
            toast = UserFacingError(
                title: "Couldn’t open session",
                message: error.localizedDescription
            )
        }
    }

    func deleteSession(id: UUID) async {
        let wasSelected = sessions.selectedSessionId == id || chat.sessionId == id
        do {
            if wasSelected {
                await services.sessionCoordinator.stop()
            }
            try await sessions.delete(id: id)
            if wasSelected {
                if let next = sessions.sortedSessions.first {
                    await selectSession(id: next.id)
                } else {
                    await createSession()
                }
            }
        } catch {
            toast = UserFacingError(
                title: "Couldn’t delete session",
                message: error.localizedDescription
            )
        }
    }

    func renameSession(id: UUID, title: String) async {
        do {
            try await sessions.rename(id: id, title: title)
            if chat.sessionId == id {
                chat.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } catch {
            toast = UserFacingError(
                title: "Couldn’t rename session",
                message: error.localizedDescription
            )
        }
    }

    func startChat(withAgent agentName: String) async {
        await createSession(agentName: agentName)
    }

    // MARK: - Setup

    func finishSetup() {
        showSetupWizard = false
        setupWizard = SetupWizardModel(services: services)
        Task {
            chat.applyDefaultsFromSettings()
            await bootstrap()
        }
    }

    // MARK: - Banners / toasts

    func dismissBanner() {
        banner = nil
    }

    func dismissToast() {
        toast = nil
    }

    var bannerActionTitle: String? {
        if chat.needsRestart { return "Restart" }
        switch authSnapshot.status {
        case .notAuthenticated: return "Sign in"
        case .error: return "Retry"
        default: return nil
        }
    }

    func handleBannerAction() {
        if chat.needsRestart {
            Task { await chat.restartProcess() }
            return
        }
        Task {
            if authSnapshot.status == .notAuthenticated {
                await signIn()
            } else {
                await refreshAuth()
            }
        }
    }

    /// Gate send with auth when status is known-not-authenticated.
    func sendChatIfAllowed() async {
        if isChatBlockedByAuth {
            banner = "Sign in to Grok to start chatting."
            toast = UserFacingError(
                title: "Sign in required",
                message: "Authenticate with Grok before sending prompts.",
                recoverySuggestion: "Use the Sign in banner or open Settings."
            )
            return
        }
        await chat.send()
    }
}

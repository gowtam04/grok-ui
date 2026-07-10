import Foundation
import GrokAgentFiles
import GrokBridge
import GrokDomain
import GrokStorage

/// Composition root for package services used by the app shell.
///
/// Builds BinaryResolver, Auth, Inspect, SessionRuntime, SessionStore,
/// PreferencesStore, and AgentRepository (component-design §5.1).
@MainActor
final class AppServices {
    let binaryResolver: GrokBinaryResolver
    let sessionCoordinator: AppSessionCoordinator
    let sessionStore: SessionStore
    let preferences: PreferencesStore
    let agentRepository: AgentRepository

    /// Last successfully resolved grok absolute path (cached for auth/inspect).
    private(set) var resolvedGrokPath: String?

    init(
        binaryResolver: GrokBinaryResolver = GrokBinaryResolver(),
        sessionCoordinator: AppSessionCoordinator? = nil,
        sessionStore: SessionStore = SessionStore(),
        preferences: PreferencesStore = PreferencesStore(),
        agentRepository: AgentRepository = AgentRepository()
    ) {
        self.binaryResolver = binaryResolver
        self.sessionCoordinator = sessionCoordinator ?? AppSessionCoordinator()
        self.sessionStore = sessionStore
        self.preferences = preferences
        self.agentRepository = agentRepository
    }

    // MARK: - Settings accessors

    var settings: AppSettings {
        get { preferences.settings }
        set { preferences.settings = newValue }
    }

    var preferACP: Bool {
        settings.useAcpStdio
    }

    var autoApproveTools: Bool {
        settings.autoApproveTools
    }

    // MARK: - Binary resolution

    /// Resolve grok binary using settings path as preferred, then detection order.
    @discardableResult
    func resolveGrokPath() async throws -> ResolvedGrokBinary {
        let resolved = try await binaryResolver.resolve(
            preferredPath: settings.grokBinaryPath
        )
        resolvedGrokPath = resolved.path
        return resolved
    }

    /// Validate a concrete path (Settings "Test" button).
    func validateGrokPath(_ path: String) async throws -> GrokVersion {
        let version = try await binaryResolver.validate(path: path)
        resolvedGrokPath = path
        return version
    }

    /// Best-effort path for auth/inspect without throwing when unresolved.
    func currentGrokPath() async -> String? {
        if let resolvedGrokPath { return resolvedGrokPath }
        if let preferred = settings.grokBinaryPath?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !preferred.isEmpty
        {
            return preferred
        }
        do {
            return try await resolveGrokPath().path
        } catch {
            return nil
        }
    }

    // MARK: - Path-scoped services

    func makeAuthService(grokPath: String) -> AuthService {
        AuthService(grokPath: grokPath)
    }

    func makeInspectClient(grokPath: String) -> InspectClient {
        InspectClient(grokPath: grokPath)
    }

    /// Auth check using the resolved or preferred path.
    func checkAuth() async -> AuthSnapshot {
        guard let path = await currentGrokPath() else {
            return AuthSnapshot(
                status: .error,
                detailMessage: "Grok CLI not found",
                checkedAt: Date(),
                usernameOrHint: nil
            )
        }
        return await makeAuthService(grokPath: path).check()
    }

    /// Inspect inventory for the given project cwd (optional).
    func inspect(cwd: String?) async throws -> GrokInspectSnapshot {
        let path: String
        if let resolvedGrokPath {
            path = resolvedGrokPath
        } else {
            path = try await resolveGrokPath().path
        }
        return try await makeInspectClient(grokPath: path).inspect(cwd: cwd)
    }
}

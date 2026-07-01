import Foundation

@MainActor
struct SessionDependencies {
    let chatViewModel: ChatViewModel
    let sessionCoordinator: SessionCoordinator
    let permissionHandler: ACPPermissionHandler

    static func makeUnavailable(sessionStore: SessionStore) -> SessionDependencies {
        let chatViewModel = ChatViewModel(grokAvailable: false, cwd: nil)
        let permissionHandler = ACPPermissionHandler(autoApprove: true)
        let sessionCoordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: sessionStore,
            transport: UnavailableTransport(),
            permissionHandler: permissionHandler
        )
        return SessionDependencies(
            chatViewModel: chatViewModel,
            sessionCoordinator: sessionCoordinator,
            permissionHandler: permissionHandler
        )
    }

    static func make(
        grokFound: Bool,
        grokURL: URL?,
        settings: AppSettings,
        sessionStore: SessionStore
    ) async -> SessionDependencies {
        let chatViewModel = ChatViewModel(grokAvailable: grokFound, cwd: nil)
        let permissionHandler = ACPPermissionHandler(autoApprove: settings.autoApprove)

        let transport: SessionTransport
        if let grokURL {
            transport = await SessionCoordinator.makeTransport(
                grokURL: grokURL,
                settings: settings,
                permissionHandler: permissionHandler
            )
        } else {
            transport = UnavailableTransport()
        }

        let sessionCoordinator = SessionCoordinator(
            chatViewModel: chatViewModel,
            sessionStore: sessionStore,
            transport: transport,
            permissionHandler: permissionHandler,
            debugLogging: settings.debugLogging
        )

        return SessionDependencies(
            chatViewModel: chatViewModel,
            sessionCoordinator: sessionCoordinator,
            permissionHandler: permissionHandler
        )
    }

    func syncSettings(_ settings: AppSettings) {
        permissionHandler.autoApprove = settings.autoApprove
    }
}
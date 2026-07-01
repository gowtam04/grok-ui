import Foundation

enum GrokAuthServiceError: Error, Equatable {
    case grokNotConfigured
    case loginFailed(String)
    case logoutFailed(String)
}

actor GrokAuthService {
    static let authFlowTimeoutSeconds: TimeInterval = 300
    static let modelsCheckTimeoutSeconds: TimeInterval = 30

    private var grokURL: URL?
    private let authFileURL: URL
    private let fileExistsAtPath: @Sendable (String) -> Bool
    private let debugLogging: Bool
    private let makeRunner: @Sendable (URL, TimeInterval) -> GrokProcessRunner

    init(
        grokURL: URL?,
        authFileURL: URL? = nil,
        fileExistsAtPath: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        debugLogging: Bool = false,
        makeRunner: @escaping @Sendable (URL, TimeInterval) -> GrokProcessRunner = { url, timeout in
            GrokProcessRunner(grokURL: url, debugLogging: false, timeoutSeconds: timeout)
        }
    ) {
        self.grokURL = grokURL
        self.authFileURL = authFileURL
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".grok/auth.json")
        self.fileExistsAtPath = fileExistsAtPath
        self.debugLogging = debugLogging
        self.makeRunner = makeRunner
    }

    func setGrokURL(_ url: URL?) {
        grokURL = url
    }

    func checkAuth() async -> AuthState {
        guard let grokURL else {
            return .error("Grok CLI is not configured.")
        }

        guard fileExistsAtPath(authFileURL.path) else {
            return .notAuthenticated
        }

        let runner = makeRunner(grokURL, Self.modelsCheckTimeoutSeconds)

        do {
            let versionResult = try await runner.run(arguments: ["--version"])
            guard versionResult.exitCode == 0 else {
                return .error("Could not read Grok version.")
            }

            let modelsResult = try await runner.run(arguments: ["models"])
            guard modelsResult.exitCode == 0 else {
                return .notAuthenticated
            }

            let version = versionResult.stdout
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .authenticated(grokVersion: version.isEmpty ? "Grok CLI" : version)
        } catch let error as GrokProcessRunnerError {
            switch error {
            case .timedOut:
                return .error("Authentication check timed out.")
            case .launchFailed(let message):
                return .error("Could not start Grok: \(message)")
            case .nonZeroExit(_, let stderr):
                let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                if detail.isEmpty {
                    return .notAuthenticated
                }
                return .error(detail)
            }
        } catch {
            return .error(error.localizedDescription)
        }
    }

    func login() async throws {
        guard let grokURL else {
            throw GrokAuthServiceError.grokNotConfigured
        }

        let runner = makeRunner(grokURL, Self.authFlowTimeoutSeconds)
        let result = try await runner.run(arguments: ["login"])

        guard result.exitCode == 0 else {
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GrokAuthServiceError.loginFailed(
                detail.isEmpty ? "Sign in failed. Try again." : detail
            )
        }
    }

    func logout() async throws {
        guard let grokURL else {
            throw GrokAuthServiceError.grokNotConfigured
        }

        let runner = makeRunner(grokURL, Self.authFlowTimeoutSeconds)
        let result = try await runner.run(arguments: ["logout"])

        guard result.exitCode == 0 else {
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GrokAuthServiceError.logoutFailed(
                detail.isEmpty ? "Sign out failed. Try again." : detail
            )
        }
    }
}
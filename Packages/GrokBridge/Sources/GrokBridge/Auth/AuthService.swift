import Foundation
import GrokDomain

// MARK: - Protocol

/// Auth status and login/logout against the local `grok` CLI (component-design §2.6).
public protocol AuthServiceProtocol: Sendable {
    /// Lightweight status probe. **Never throws** — maps failures to `.error`.
    func check() async -> AuthSnapshot

    /// Runs `grok login` and waits for exit. Throws on non-zero exit.
    func login() async throws

    /// Runs `grok logout` and waits for exit. Throws on non-zero exit.
    func logout() async throws
}

// MARK: - Auth file reading (injectable)

/// Reads `~/.grok/auth.json` bytes without logging contents (api-design §1, §6).
public protocol AuthFileReading: Sendable {
    /// Raw file bytes, or `nil` if the file is missing.
    func readAuthFile() throws -> Data?
}

/// Production reader: `homeDirectory/.grok/auth.json`.
public struct HomeAuthFileReader: AuthFileReading, Sendable {
    private let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public func readAuthFile() throws -> Data? {
        let url = homeDirectory
            .appendingPathComponent(".grok")
            .appendingPathComponent("auth.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return try Data(contentsOf: url)
    }
}

// MARK: - Implementation

/// Checks auth via inspect auth section (when present) else `~/.grok/auth.json` shape;
/// login/logout spawn `grok login` / `grok logout`.
public struct AuthService: AuthServiceProtocol {
    private let grokPath: String
    private let runner: ProcessRunner
    private let authFileReader: any AuthFileReading
    private let now: @Sendable () -> Date

    public init(
        grokPath: String,
        runner: ProcessRunner = ProcessRunner(),
        authFileReader: any AuthFileReading = HomeAuthFileReader(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.grokPath = grokPath
        self.runner = runner
        self.authFileReader = authFileReader
        self.now = now
    }

    // MARK: check

    public func check() async -> AuthSnapshot {
        let checkedAt = now()

        // 1. Prefer inspect JSON auth section when the CLI emits one.
        if let fromInspect = await checkViaInspect(checkedAt: checkedAt) {
            return fromInspect
        }

        // 2. Fallback: presence/shape of ~/.grok/auth.json (never log contents).
        return checkViaAuthFile(checkedAt: checkedAt)
    }

    // MARK: login / logout

    public func login() async throws {
        try await runAuthCommand(arguments: ["login"], label: "login")
    }

    public func logout() async throws {
        try await runAuthCommand(arguments: ["logout"], label: "logout")
    }

    // MARK: - Private

    /// When inspect succeeds and includes an auth hint with a clear signal, map it.
    /// Returns `nil` to fall through to auth.json (no auth section / inconclusive).
    private func checkViaInspect(checkedAt: Date) async -> AuthSnapshot? {
        let path = grokPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }

        let client = InspectClient(grokPath: path, runner: runner)
        let snapshot: GrokInspectSnapshot
        do {
            snapshot = try await client.inspect(cwd: nil)
        } catch {
            // Inspect failure is non-fatal for auth; auth.json is the fallback.
            return nil
        }

        guard let hint = snapshot.authHint else {
            return nil
        }

        // Explicit boolean is authoritative when present.
        if let isAuthenticated = hint.isAuthenticated {
            if isAuthenticated {
                return AuthSnapshot(
                    status: .authenticated,
                    detailMessage: nil,
                    checkedAt: checkedAt,
                    usernameOrHint: hint.usernameOrHint
                )
            }
            return AuthSnapshot(
                status: .notAuthenticated,
                detailMessage: hint.detailMessage,
                checkedAt: checkedAt,
                usernameOrHint: nil
            )
        }

        // Hint with identity but no flag → treat as authenticated.
        if let username = hint.usernameOrHint, !username.isEmpty {
            return AuthSnapshot(
                status: .authenticated,
                detailMessage: nil,
                checkedAt: checkedAt,
                usernameOrHint: username
            )
        }

        return nil
    }

    private func checkViaAuthFile(checkedAt: Date) -> AuthSnapshot {
        let data: Data?
        do {
            data = try authFileReader.readAuthFile()
        } catch {
            return AuthSnapshot(
                status: .error,
                detailMessage: "Could not read auth status",
                checkedAt: checkedAt,
                usernameOrHint: nil
            )
        }

        guard let data else {
            return AuthSnapshot(
                status: .notAuthenticated,
                detailMessage: nil,
                checkedAt: checkedAt,
                usernameOrHint: nil
            )
        }

        return AuthFileProbe.snapshot(from: data, checkedAt: checkedAt)
    }

    private func runAuthCommand(arguments: [String], label: String) async throws {
        let path = grokPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            throw BridgeError.processFailed(detail: "grok path is empty; cannot \(label)")
        }

        let config = ProcessConfiguration(
            executableURL: URL(fileURLWithPath: path),
            arguments: arguments
        )

        let capture: ProcessCapture
        do {
            capture = try await InspectClient.runCapture(config: config, runner: runner)
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError.processFailed(detail: "grok \(label) failed: \(error.localizedDescription)")
        }

        guard ProcessExitInterpretation.isSuccess(capture.exitCode) else {
            let stderr = capture.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            // Redact token-like fragments if they ever appear on stderr.
            let safe = AuthRedaction.redactSensitive(stderr)
            let detail = safe.isEmpty
                ? "grok \(label) exited with code \(capture.exitCode)"
                : "grok \(label) exit \(capture.exitCode): \(safe)"
            throw BridgeError.processFailed(detail: detail)
        }
    }
}

// MARK: - Auth file shape probe (no secret logging)

/// Interprets `auth.json` structure for “looks valid” without retaining secrets.
enum AuthFileProbe {
    /// Map auth.json bytes → `AuthSnapshot`. Does not log raw contents.
    static func snapshot(from data: Data, checkedAt: Date) -> AuthSnapshot {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            return AuthSnapshot(
                status: .error,
                detailMessage: "auth file is not valid JSON",
                checkedAt: checkedAt,
                usernameOrHint: nil
            )
        }

        // Map form: { "<issuer::client>": { email, user_id, … }, … }
        if let root = object as? [String: Any] {
            if root.isEmpty {
                return AuthSnapshot(
                    status: .notAuthenticated,
                    detailMessage: nil,
                    checkedAt: checkedAt,
                    usernameOrHint: nil
                )
            }

            var hint: String?
            var foundCredential = false

            for (_, value) in root {
                guard let entry = value as? [String: Any] else { continue }
                if let identity = identityHint(from: entry) {
                    hint = identity
                    foundCredential = true
                    break
                }
                if looksLikeCredentialEntry(entry) {
                    foundCredential = true
                    // Keep scanning for a better identity hint.
                }
            }

            if foundCredential {
                return AuthSnapshot(
                    status: .authenticated,
                    detailMessage: nil,
                    checkedAt: checkedAt,
                    usernameOrHint: hint
                )
            }

            // Non-empty object but no recognizable credential entries.
            return AuthSnapshot(
                status: .notAuthenticated,
                detailMessage: nil,
                checkedAt: checkedAt,
                usernameOrHint: nil
            )
        }

        // Array of entries (forward-compat).
        if let array = object as? [Any] {
            if array.isEmpty {
                return AuthSnapshot(
                    status: .notAuthenticated,
                    detailMessage: nil,
                    checkedAt: checkedAt,
                    usernameOrHint: nil
                )
            }
            for item in array {
                guard let entry = item as? [String: Any] else { continue }
                if let identity = identityHint(from: entry) {
                    return AuthSnapshot(
                        status: .authenticated,
                        detailMessage: nil,
                        checkedAt: checkedAt,
                        usernameOrHint: identity
                    )
                }
                if looksLikeCredentialEntry(entry) {
                    return AuthSnapshot(
                        status: .authenticated,
                        detailMessage: nil,
                        checkedAt: checkedAt,
                        usernameOrHint: nil
                    )
                }
            }
            return AuthSnapshot(
                status: .notAuthenticated,
                detailMessage: nil,
                checkedAt: checkedAt,
                usernameOrHint: nil
            )
        }

        return AuthSnapshot(
            status: .error,
            detailMessage: "auth file has unexpected shape",
            checkedAt: checkedAt,
            usernameOrHint: nil
        )
    }

    /// Safe identity fields only — never token / key / secret values.
    private static func identityHint(from entry: [String: Any]) -> String? {
        let candidates = ["email", "username", "first_name", "name", "user_id", "principal_id"]
        for key in candidates {
            if let value = entry[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private static func looksLikeCredentialEntry(_ entry: [String: Any]) -> Bool {
        // Presence of auth-mode or any credential-ish key indicates a stored session.
        // Values are never inspected or logged.
        let keys = Set(entry.keys.map { $0.lowercased() })
        let markers: Set<String> = [
            "auth_mode", "authmode",
            "key", "refresh_token", "access_token",
            "expires_at", "oidc_issuer", "oidc_client_id",
            "user_id", "email", "principal_id",
        ]
        return !keys.isDisjoint(with: markers)
    }
}

// MARK: - Redaction

enum AuthRedaction {
    /// Best-effort redaction of token-like substrings in CLI stderr before surfacing.
    static func redactSensitive(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        // Long base64/jwt-ish runs and bearer tokens.
        var result = text
        let patterns = [
            #"(?i)(bearer\s+)\S+"#,
            #"(?i)(token[=:\s]+)\S+"#,
            #"(?i)(refresh[_-]?token[=:\s]+)\S+"#,
            #"(?i)(api[_-]?key[=:\s]+)\S+"#,
            #"[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, // JWT-ish
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: range,
                withTemplate: "$1<redacted>"
            )
        }
        return result
    }
}

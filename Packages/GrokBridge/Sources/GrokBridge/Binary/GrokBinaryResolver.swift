import Foundation

// MARK: - Protocols

/// File-system probes used by `GrokBinaryResolver` (injectable for unit tests).
public protocol FileSystemChecking: Sendable {
    func fileExists(at path: String) -> Bool
    func isExecutableFile(at path: String) -> Bool
}

/// Version probe (`grok --version`) used by `GrokBinaryResolver`.
public protocol VersionChecking: Sendable {
    func version(at path: String) async throws -> GrokVersion
}

// MARK: - Value types

/// Parsed / raw output of `grok --version`.
public struct GrokVersion: Equatable, Sendable {
    public let raw: String

    public init(raw: String) {
        self.raw = raw
    }
}

/// A path that passed existence, executability, and version checks.
public struct ResolvedGrokBinary: Equatable, Sendable {
    public let path: String
    public let version: GrokVersion

    public init(path: String, version: GrokVersion) {
        self.path = path
        self.version = version
    }
}

// MARK: - Default file system

/// Production `FileSystemChecking` backed by `FileManager`.
public struct FoundationFileSystem: FileSystemChecking, Sendable {
    public init() {}

    public func fileExists(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    public func isExecutableFile(at path: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: path)
    }
}

// MARK: - Default version checker (ProcessRunner integration)

/// Runs `grok --version` via `ProcessRunner` and maps exit 0 + stdout → `GrokVersion`.
public struct ProcessVersionChecker: VersionChecking, Sendable {
    private let runner: ProcessRunner

    public init(runner: ProcessRunner = ProcessRunner()) {
        self.runner = runner
    }

    public func version(at path: String) async throws -> GrokVersion {
        let url = URL(fileURLWithPath: path)
        let config = ProcessConfiguration.versionCheck(executableURL: url)

        var stdout: [String] = []
        var stderr: [String] = []
        var exitCode: Int32?

        do {
            for try await event in runner.run(config) {
                switch event {
                case .stdoutLine(let line):
                    stdout.append(line)
                case .stderrLine(let line):
                    stderr.append(line)
                case .exited(let code):
                    exitCode = code
                }
            }
        } catch let error as BridgeError {
            throw BridgeError.versionCheckFailed(path: path, detail: error.localizedDescription)
        } catch {
            throw BridgeError.versionCheckFailed(path: path, detail: String(describing: error))
        }

        guard let code = exitCode else {
            throw BridgeError.versionCheckFailed(path: path, detail: "process ended without exit code")
        }
        guard ProcessExitInterpretation.isSuccess(code) else {
            let detail = stderr.joined(separator: "\n").isEmpty
                ? "exit \(code)"
                : "exit \(code): \(stderr.joined(separator: "\n"))"
            throw BridgeError.versionCheckFailed(path: path, detail: detail)
        }

        let raw = stdout.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let versionRaw = raw.isEmpty ? "unknown" : raw
        return GrokVersion(raw: versionRaw)
    }
}

// MARK: - Resolver

/// Locates a valid `grok` binary using the documented detection order.
///
/// Detection order:
/// 1. Preferred / settings path (when non-blank **and** valid)
/// 2. `homeDirectory` + `/.grok/bin/grok`
/// 3. `/usr/local/bin/grok`
/// 4. `/opt/homebrew/bin/grok`
/// 5. Injected `shellWhich` (login-shell `which grok` in production)
///
/// Valid path = exists + executable + `version(at:)` succeeds.
public struct GrokBinaryResolver: Sendable {
    private let fileSystem: any FileSystemChecking
    private let versionChecker: any VersionChecking
    private let homeDirectory: URL
    private let shellWhich: (@Sendable () async throws -> String?)?

    public init(
        fileSystem: any FileSystemChecking,
        versionChecker: any VersionChecking,
        homeDirectory: URL,
        shellWhich: (@Sendable () async throws -> String?)? = nil
    ) {
        self.fileSystem = fileSystem
        self.versionChecker = versionChecker
        self.homeDirectory = homeDirectory
        self.shellWhich = shellWhich
    }

    /// Convenience production init: Foundation FS, `ProcessVersionChecker`, real home,
    /// and login-shell `which grok` via `ProcessRunner`.
    public init() {
        let runner = ProcessRunner()
        self.fileSystem = FoundationFileSystem()
        self.versionChecker = ProcessVersionChecker(runner: runner)
        self.homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        self.shellWhich = {
            try await Self.loginShellWhichGrok(runner: runner)
        }
    }

    /// Validates a single path strictly (throws specific `BridgeError` cases).
    public func validate(path: String) async throws -> GrokVersion {
        guard fileSystem.fileExists(at: path) else {
            throw BridgeError.binaryMissing(path: path)
        }
        guard fileSystem.isExecutableFile(at: path) else {
            throw BridgeError.binaryNotExecutable(path: path)
        }
        do {
            return try await versionChecker.version(at: path)
        } catch let error as BridgeError {
            // Preserve versionCheckFailed / rethrow known bridge errors.
            throw error
        } catch {
            throw BridgeError.versionCheckFailed(path: path, detail: String(describing: error))
        }
    }

    /// First valid candidate in detection order, or `.binaryNotFound`.
    public func resolve(preferredPath: String?) async throws -> ResolvedGrokBinary {
        // 1. Preferred path (settings) when provided and non-blank.
        if let preferred = normalizedPreferred(preferredPath) {
            if let resolved = await tryResolveCandidate(preferred) {
                return resolved
            }
        }

        // 2–4. Well-known install locations.
        for candidate in wellKnownCandidates() {
            if let resolved = await tryResolveCandidate(candidate) {
                return resolved
            }
        }

        // 5. Login-shell which (best-effort; plumbing errors → not found).
        if let shellWhich {
            do {
                if let shellPath = try await shellWhich() {
                    let trimmed = shellPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty, let resolved = await tryResolveCandidate(trimmed) {
                        return resolved
                    }
                }
            } catch {
                // Collapse shell failures to binaryNotFound (user-facing CTA).
            }
        }

        throw BridgeError.binaryNotFound
    }

    // MARK: - Private

    private func normalizedPreferred(_ preferredPath: String?) -> String? {
        guard let preferredPath else { return nil }
        let trimmed = preferredPath.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func wellKnownCandidates() -> [String] {
        let defaultInstall = homeDirectory
            .appendingPathComponent(".grok")
            .appendingPathComponent("bin")
            .appendingPathComponent("grok")
            .path
        return [
            defaultInstall,
            "/usr/local/bin/grok",
            "/opt/homebrew/bin/grok",
        ]
    }

    /// Soft probe for resolve fall-through: missing / non-executable / version fail → nil.
    private func tryResolveCandidate(_ path: String) async -> ResolvedGrokBinary? {
        guard fileSystem.fileExists(at: path) else { return nil }
        guard fileSystem.isExecutableFile(at: path) else { return nil }
        do {
            let version = try await versionChecker.version(at: path)
            return ResolvedGrokBinary(path: path, version: version)
        } catch {
            return nil
        }
    }

    /// Production shell which: `/bin/zsh -l -c 'which grok'`.
    private static func loginShellWhichGrok(runner: ProcessRunner) async throws -> String? {
        let config = ProcessConfiguration.loginShellWhichGrok()
        var stdout: [String] = []
        var exitCode: Int32?

        for try await event in runner.run(config) {
            switch event {
            case .stdoutLine(let line):
                stdout.append(line)
            case .stderrLine:
                break
            case .exited(let code):
                exitCode = code
            }
        }

        guard let code = exitCode, ProcessExitInterpretation.isSuccess(code) else {
            return nil
        }
        let path = stdout
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }
}

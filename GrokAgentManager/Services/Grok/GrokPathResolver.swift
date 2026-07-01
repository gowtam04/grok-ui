import Foundation

enum GrokPathResolverError: Error, Equatable {
    case notExecutable
    case versionCheckFailed(String)
}

struct GrokPathResolver {
    private let homeDirectoryProvider: () -> URL
    private let fileExistsAtPath: (String) -> Bool
    private let isExecutableAtPath: (String) -> Bool
    private let whichGrokViaLoginShell: @Sendable () async -> String?
    private let debugLogging: Bool
    private let processTimeoutSeconds: TimeInterval

    init(
        homeDirectoryProvider: @escaping () -> URL = { FileManager.default.homeDirectoryForCurrentUser },
        fileExistsAtPath: @escaping (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        isExecutableAtPath: @escaping (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        whichGrokViaLoginShell: @escaping @Sendable () async -> String? = GrokPathResolver.defaultWhichGrokViaLoginShell,
        debugLogging: Bool = false,
        processTimeoutSeconds: TimeInterval = GrokProcessRunner.defaultTimeoutSeconds
    ) {
        self.homeDirectoryProvider = homeDirectoryProvider
        self.fileExistsAtPath = fileExistsAtPath
        self.isExecutableAtPath = isExecutableAtPath
        self.whichGrokViaLoginShell = whichGrokViaLoginShell
        self.debugLogging = debugLogging
        self.processTimeoutSeconds = processTimeoutSeconds
    }

    func resolve(configuredPath: String?) async -> URL? {
        if let trimmed = configuredPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmed.isEmpty,
           isValidCandidate(at: trimmed) {
            return URL(fileURLWithPath: trimmed)
        }

        return await detectDefault()
    }

    func detectDefault() async -> URL? {
        for path in fixedCandidatePaths() {
            if isValidCandidate(at: path) {
                return URL(fileURLWithPath: path)
            }
        }

        if let shellPath = await whichGrokViaLoginShell(),
           isValidCandidate(at: shellPath) {
            return URL(fileURLWithPath: shellPath)
        }

        return nil
    }

    func validate(at url: URL) async throws -> String {
        guard isValidCandidate(at: url.path) else {
            throw GrokPathResolverError.notExecutable
        }

        let runner = GrokProcessRunner(
            grokURL: url,
            debugLogging: debugLogging,
            timeoutSeconds: processTimeoutSeconds
        )
        let result: ProcessResult
        do {
            result = try await runner.run(arguments: ["--version"])
        } catch let error as GrokProcessRunnerError {
            switch error {
            case .timedOut(let seconds):
                throw GrokPathResolverError.versionCheckFailed("grok --version timed out after \(Int(seconds)) seconds")
            case .launchFailed(let detail):
                throw GrokPathResolverError.versionCheckFailed(detail)
            case .nonZeroExit(let code, let stderr):
                let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                throw GrokPathResolverError.versionCheckFailed(
                    detail.isEmpty ? "grok --version exited with code \(code)" : detail
                )
            }
        }

        guard result.exitCode == 0 else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = message.isEmpty ? "grok --version exited with code \(result.exitCode)" : message
            throw GrokPathResolverError.versionCheckFailed(detail)
        }

        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func isValidExecutable(at path: String) -> Bool {
        isValidCandidate(at: path)
    }

    // MARK: - Private

    private func fixedCandidatePaths() -> [String] {
        let home = homeDirectoryProvider()
        return [
            home.appendingPathComponent(".grok/bin/grok").path,
            "/usr/local/bin/grok",
            "/opt/homebrew/bin/grok",
        ]
    }

    private func isValidCandidate(at path: String) -> Bool {
        fileExistsAtPath(path) && isExecutableAtPath(path)
    }

    private static func defaultWhichGrokViaLoginShell() async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-l", "-c", "which grok"]

            let stdoutPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = Pipe()

            do {
                try process.run()
            } catch {
                return nil
            }

            let timeoutNanoseconds: UInt64 = 10_000_000_000
            let completed = await withTaskGroup(of: Bool.self) { group in
                group.addTask {
                    process.waitUntilExit()
                    return true
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                    if process.isRunning {
                        process.terminate()
                    }
                    return false
                }
                let first = await group.next() ?? false
                group.cancelAll()
                return first
            }

            guard completed, process.terminationStatus == 0 else { return nil }

            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let path = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let path, !path.isEmpty else { return nil }
            return path
        }.value
    }
}
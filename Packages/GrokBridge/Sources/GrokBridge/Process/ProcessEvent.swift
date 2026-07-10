import Foundation

// MARK: - ProcessEvent

/// Line-oriented events from a child process stdout/stderr plus terminal exit.
public enum ProcessEvent: Equatable, Sendable {
    case stdoutLine(String)
    case stderrLine(String)
    case exited(code: Int32)
}

// MARK: - ProcessConfiguration

/// Explicit executable URL + argv for `ProcessRunner` (never PATH alone).
public struct ProcessConfiguration: Equatable, Sendable {
    public var executableURL: URL
    public var arguments: [String]
    public var currentDirectoryURL: URL?
    /// `nil` means inherit the parent process environment (do not inject API keys).
    public var environment: [String: String]?

    public init(
        executableURL: URL,
        arguments: [String] = [],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]? = nil
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.currentDirectoryURL = currentDirectoryURL
        self.environment = environment
    }

    /// `grok --version` (api-design §1).
    public static func versionCheck(executableURL: URL) -> ProcessConfiguration {
        ProcessConfiguration(executableURL: executableURL, arguments: ["--version"])
    }

    /// `/bin/zsh -l -c 'which grok'` (api-design §1 Environment).
    public static func loginShellWhichGrok(
        shellURL: URL = URL(fileURLWithPath: "/bin/zsh")
    ) -> ProcessConfiguration {
        ProcessConfiguration(
            executableURL: shellURL,
            arguments: ["-l", "-c", "which grok"]
        )
    }
}

// MARK: - ProcessExitInterpretation

/// Pure helper for “did this exit code mean success?”
public enum ProcessExitInterpretation {
    /// `true` iff `code == 0`.
    public static func isSuccess(_ code: Int32) -> Bool {
        code == 0
    }
}

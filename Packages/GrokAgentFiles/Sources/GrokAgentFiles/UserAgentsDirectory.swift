import Foundation

/// Resolves the user agents directory (`~/.grok/agents` in production).
public enum UserAgentsDirectory {
    /// Production path: `~/.grok/agents`.
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".grok", isDirectory: true)
            .appendingPathComponent("agents", isDirectory: true)
    }

    /// Project agents directory for a given working directory: `<cwd>/.grok/agents`.
    public static func projectAgentsURL(cwd: String) -> URL {
        URL(fileURLWithPath: cwd, isDirectory: true)
            .appendingPathComponent(".grok", isDirectory: true)
            .appendingPathComponent("agents", isDirectory: true)
    }
}

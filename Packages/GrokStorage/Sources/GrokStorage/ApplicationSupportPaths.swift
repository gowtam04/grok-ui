import Foundation

/// Standard on-disk layout under Application Support (ADR-005).
///
/// ```
/// ~/Library/Application Support/GrokAgentManager/
///   sessions/
///     index.json
///     {sessionId}.json
///   logs/
/// ```
public enum ApplicationSupportPaths: Sendable {
    public static let appFolderName = "GrokAgentManager"

    /// `~/Library/Application Support/GrokAgentManager/`
    public static var appSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(appFolderName, isDirectory: true)
    }

    /// `…/GrokAgentManager/sessions/`
    public static var sessionsDirectory: URL {
        appSupportDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    /// `…/sessions/index.json`
    public static var sessionIndexURL: URL {
        sessionsDirectory.appendingPathComponent("index.json")
    }

    /// `…/sessions/{id}.json`
    public static func sessionDocumentURL(id: UUID) -> URL {
        sessionsDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    /// `…/GrokAgentManager/logs/`
    public static var logsDirectory: URL {
        appSupportDirectory.appendingPathComponent("logs", isDirectory: true)
    }

    // MARK: - Relative to an injectable base (tests / custom roots)

    public static func sessionsDirectory(under baseDirectory: URL) -> URL {
        baseDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    public static func sessionIndexURL(under baseDirectory: URL) -> URL {
        sessionsDirectory(under: baseDirectory).appendingPathComponent("index.json")
    }

    public static func sessionDocumentURL(id: UUID, under baseDirectory: URL) -> URL {
        sessionsDirectory(under: baseDirectory)
            .appendingPathComponent("\(id.uuidString).json")
    }
}

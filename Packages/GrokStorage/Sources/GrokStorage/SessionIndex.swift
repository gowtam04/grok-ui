import Foundation

/// On-disk session index (`sessions/index.json`).
public struct SessionIndex: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var sessions: [SessionSummary]

    public init(
        version: Int = SessionIndex.currentVersion,
        sessions: [SessionSummary] = []
    ) {
        self.version = version
        self.sessions = sessions
    }
}

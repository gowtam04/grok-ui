import Foundation

struct ProjectSessionGroup: Identifiable, Equatable {
    let id: String
    let projectName: String
    let cwdPath: String
    let sessions: [ChatSession]

    var latestUpdatedAt: Date {
        sessions.map(\.updatedAt).max() ?? .distantPast
    }
}

enum ProjectSessionGrouper {
    static func group(
        _ sessions: [ChatSession],
        pinnedPaths: [String] = []
    ) -> [ProjectSessionGroup] {
        var grouped = Dictionary(grouping: sessions) { session in
            projectKey(for: session.cwdPath)
        }

        for pinnedPath in pinnedPaths {
            let key = projectKey(for: pinnedPath)
            if grouped[key] == nil {
                grouped[key] = []
            }
        }

        let groups = grouped.map { key, sessions in
            let sorted = sessions.sorted { $0.updatedAt > $1.updatedAt }
            let cwdPath = sorted.first?.cwdPath ?? key
            return ProjectSessionGroup(
                id: key,
                projectName: displayName(for: cwdPath),
                cwdPath: cwdPath,
                sessions: sorted
            )
        }

        let withSessions = groups
            .filter { !$0.sessions.isEmpty }
            .sorted { $0.latestUpdatedAt > $1.latestUpdatedAt }

        let pinnedOrder = pinnedPaths.map { projectKey(for: $0) }
        let withoutSessions = groups
            .filter { $0.sessions.isEmpty }
            .sorted { lhs, rhs in
                let lhsIndex = pinnedOrder.firstIndex(of: lhs.id) ?? Int.max
                let rhsIndex = pinnedOrder.firstIndex(of: rhs.id) ?? Int.max
                return lhsIndex < rhsIndex
            }

        return withSessions + withoutSessions
    }

    static func normalizePath(_ path: String) -> String {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }

    static func filter(
        _ sessions: [ChatSession],
        query: String
    ) -> [ChatSession] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sessions }

        let needle = trimmed.lowercased()
        return sessions.filter { session in
            session.title.lowercased().contains(needle)
                || session.cwdPath.lowercased().contains(needle)
                || (session.agentName?.lowercased().contains(needle) ?? false)
        }
    }

    private static func projectKey(for cwdPath: String) -> String {
        cwdPath
    }

    private static func displayName(for cwdPath: String) -> String {
        URL(fileURLWithPath: cwdPath, isDirectory: true).lastPathComponent
    }
}
import Foundation

struct AppSettings: Equatable, Codable {
    var grokPath: String
    var defaultCwd: String
    var defaultModel: String
    var autoApprove: Bool
    var useACP: Bool
    var hasCompletedSetup: Bool
    var debugLogging: Bool
    var pinnedProjectPaths: [String]

    static var defaults: AppSettings {
        let projectsPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects")
            .path

        return AppSettings(
            grokPath: "",
            defaultCwd: projectsPath,
            defaultModel: "grok-build",
            autoApprove: true,
            useACP: true,
            hasCompletedSetup: false,
            debugLogging: false,
            pinnedProjectPaths: []
        )
    }
}
import Foundation
import Observation

@Observable
final class SettingsStore {
    var settings: AppSettings

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.settings = Self.load(from: userDefaults)
    }

    func save() {
        userDefaults.set(settings.grokPath, forKey: Keys.grokPath)
        userDefaults.set(settings.defaultCwd, forKey: Keys.defaultCwd)
        userDefaults.set(settings.defaultModel, forKey: Keys.defaultModel)
        userDefaults.set(settings.autoApprove, forKey: Keys.autoApprove)
        userDefaults.set(settings.useACP, forKey: Keys.useACP)
        userDefaults.set(settings.hasCompletedSetup, forKey: Keys.hasCompletedSetup)
        userDefaults.set(settings.debugLogging, forKey: Keys.debugLogging)
        userDefaults.set(settings.pinnedProjectPaths, forKey: Keys.pinnedProjectPaths)
    }

    // MARK: - Private

    private enum Keys {
        static let grokPath = "settings.grokPath"
        static let defaultCwd = "settings.defaultCwd"
        static let defaultModel = "settings.defaultModel"
        static let autoApprove = "settings.autoApprove"
        static let useACP = "settings.useACP"
        static let hasCompletedSetup = "settings.hasCompletedSetup"
        static let debugLogging = "settings.debugLogging"
        static let pinnedProjectPaths = "settings.pinnedProjectPaths"
    }

    private static func load(from userDefaults: UserDefaults) -> AppSettings {
        guard userDefaults.object(forKey: Keys.grokPath) != nil else {
            return .defaults
        }

        return AppSettings(
            grokPath: userDefaults.string(forKey: Keys.grokPath) ?? "",
            defaultCwd: userDefaults.string(forKey: Keys.defaultCwd) ?? AppSettings.defaults.defaultCwd,
            defaultModel: userDefaults.string(forKey: Keys.defaultModel) ?? AppSettings.defaults.defaultModel,
            autoApprove: userDefaults.object(forKey: Keys.autoApprove) as? Bool ?? AppSettings.defaults.autoApprove,
            useACP: userDefaults.object(forKey: Keys.useACP) as? Bool ?? AppSettings.defaults.useACP,
            hasCompletedSetup: userDefaults.bool(forKey: Keys.hasCompletedSetup),
            debugLogging: userDefaults.object(forKey: Keys.debugLogging) as? Bool ?? AppSettings.defaults.debugLogging,
            pinnedProjectPaths: userDefaults.stringArray(forKey: Keys.pinnedProjectPaths) ?? []
        )
    }
}
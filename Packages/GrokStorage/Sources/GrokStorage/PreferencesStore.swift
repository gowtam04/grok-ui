import Foundation
import GrokDomain

// MARK: - Protocol

/// UserDefaults-backed preferences (ADR-010, component-design §3.2).
public protocol PreferencesStoreProtocol: AnyObject {
    var settings: AppSettings { get set }
}

// MARK: - Keys

enum PreferencesKeys {
    static let grokBinaryPath = "grokBinaryPath"
    static let defaultCwd = "defaultCwd"
    static let defaultModel = "defaultModel"
    static let defaultAgentName = "defaultAgentName"
    static let autoApproveTools = "autoApproveTools"
    static let useAcpStdio = "useAcpStdio"
    static let debugLogging = "debugLogging"
    static let setupCompleted = "setupCompleted"
    static let lastFolderPickerPath = "lastFolderPickerPath"
}

// MARK: - Store

/// Persists `AppSettings` field-by-field in UserDefaults suite `com.xai.GrokAgentManager`.
public final class PreferencesStore: PreferencesStoreProtocol, @unchecked Sendable {
    public static let suiteName = "com.xai.GrokAgentManager"

    private let defaults: UserDefaults

    public var settings: AppSettings {
        get { load() }
        set { persist(newValue) }
    }

    /// Production: suite `com.xai.GrokAgentManager`. Falls back to `.standard` if suite is unavailable.
    public convenience init() {
        self.init(suiteName: Self.suiteName)
    }

    /// Isolated suite (tests / multi-profile).
    public convenience init(suiteName: String) {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.init(userDefaults: defaults)
    }

    /// Fully injectable `UserDefaults` (unit tests).
    public init(userDefaults: UserDefaults) {
        self.defaults = userDefaults
    }

    // MARK: - Defaults helpers

    /// Documented production defaults (`data-model.md` AppSettings).
    public static func makeDefaultSettings(
        fileManager: FileManager = .default,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> AppSettings {
        AppSettings(
            grokBinaryPath: nil,
            defaultCwd: resolvedDefaultCwd(fileManager: fileManager, homeDirectory: homeDirectory),
            defaultModel: nil,
            defaultAgentName: nil,
            autoApproveTools: true,
            useAcpStdio: true,
            debugLogging: false,
            setupCompleted: false,
            lastFolderPickerPath: nil
        )
    }

    /// `~/Projects` when it exists as a directory; otherwise home.
    public static func resolvedDefaultCwd(
        fileManager: FileManager = .default,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String {
        let projects = homeDirectory.appendingPathComponent("Projects", isDirectory: true)
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: projects.path, isDirectory: &isDir), isDir.boolValue {
            return projects.path
        }
        return homeDirectory.path
    }

    // MARK: - Load / persist

    private func load() -> AppSettings {
        let defaultsShape = Self.makeDefaultSettings()

        let defaultCwd: String
        if let stored = defaults.string(forKey: PreferencesKeys.defaultCwd), !stored.isEmpty {
            defaultCwd = stored
        } else {
            defaultCwd = defaultsShape.defaultCwd
        }

        // Bools: only override when the key is present so missing → documented defaults.
        let autoApprove: Bool
        if defaults.object(forKey: PreferencesKeys.autoApproveTools) != nil {
            autoApprove = defaults.bool(forKey: PreferencesKeys.autoApproveTools)
        } else {
            autoApprove = defaultsShape.autoApproveTools
        }

        let useAcp: Bool
        if defaults.object(forKey: PreferencesKeys.useAcpStdio) != nil {
            useAcp = defaults.bool(forKey: PreferencesKeys.useAcpStdio)
        } else {
            useAcp = defaultsShape.useAcpStdio
        }

        let debug: Bool
        if defaults.object(forKey: PreferencesKeys.debugLogging) != nil {
            debug = defaults.bool(forKey: PreferencesKeys.debugLogging)
        } else {
            debug = defaultsShape.debugLogging
        }

        let setupDone: Bool
        if defaults.object(forKey: PreferencesKeys.setupCompleted) != nil {
            setupDone = defaults.bool(forKey: PreferencesKeys.setupCompleted)
        } else {
            setupDone = defaultsShape.setupCompleted
        }

        return AppSettings(
            grokBinaryPath: optionalString(PreferencesKeys.grokBinaryPath),
            defaultCwd: defaultCwd,
            defaultModel: optionalString(PreferencesKeys.defaultModel),
            defaultAgentName: optionalString(PreferencesKeys.defaultAgentName),
            autoApproveTools: autoApprove,
            useAcpStdio: useAcp,
            debugLogging: debug,
            setupCompleted: setupDone,
            lastFolderPickerPath: optionalString(PreferencesKeys.lastFolderPickerPath)
        )
    }

    private func persist(_ settings: AppSettings) {
        setOptionalString(settings.grokBinaryPath, forKey: PreferencesKeys.grokBinaryPath)
        defaults.set(settings.defaultCwd, forKey: PreferencesKeys.defaultCwd)
        setOptionalString(settings.defaultModel, forKey: PreferencesKeys.defaultModel)
        setOptionalString(settings.defaultAgentName, forKey: PreferencesKeys.defaultAgentName)
        defaults.set(settings.autoApproveTools, forKey: PreferencesKeys.autoApproveTools)
        defaults.set(settings.useAcpStdio, forKey: PreferencesKeys.useAcpStdio)
        defaults.set(settings.debugLogging, forKey: PreferencesKeys.debugLogging)
        defaults.set(settings.setupCompleted, forKey: PreferencesKeys.setupCompleted)
        setOptionalString(settings.lastFolderPickerPath, forKey: PreferencesKeys.lastFolderPickerPath)
    }

    private func optionalString(_ key: String) -> String? {
        guard let value = defaults.string(forKey: key) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func setOptionalString(_ value: String?, forKey key: String) {
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

// MARK: - AppSettings convenience

extension AppSettings {
    /// Alias for `PreferencesStore.makeDefaultSettings()`.
    public static func makeDefault() -> AppSettings {
        PreferencesStore.makeDefaultSettings()
    }
}

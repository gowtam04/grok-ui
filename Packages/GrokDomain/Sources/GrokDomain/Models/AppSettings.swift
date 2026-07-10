import Foundation

/// User-facing application settings (persisted via UserDefaults by GrokStorage).
public struct AppSettings: Codable, Equatable, Sendable {
    public var grokBinaryPath: String?
    public var defaultCwd: String
    public var defaultModel: String?
    public var defaultAgentName: String?
    public var autoApproveTools: Bool
    public var useAcpStdio: Bool
    public var debugLogging: Bool
    public var setupCompleted: Bool
    public var lastFolderPickerPath: String?

    public init(
        grokBinaryPath: String?,
        defaultCwd: String,
        defaultModel: String?,
        defaultAgentName: String?,
        autoApproveTools: Bool,
        useAcpStdio: Bool,
        debugLogging: Bool,
        setupCompleted: Bool,
        lastFolderPickerPath: String?
    ) {
        self.grokBinaryPath = grokBinaryPath
        self.defaultCwd = defaultCwd
        self.defaultModel = defaultModel
        self.defaultAgentName = defaultAgentName
        self.autoApproveTools = autoApproveTools
        self.useAcpStdio = useAcpStdio
        self.debugLogging = debugLogging
        self.setupCompleted = setupCompleted
        self.lastFolderPickerPath = lastFolderPickerPath
    }
}

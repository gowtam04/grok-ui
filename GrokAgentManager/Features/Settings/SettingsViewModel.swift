import AppKit
import Foundation
import Observation

@Observable
@MainActor
final class SettingsViewModel {
    var grokPathText: String = ""
    var validatedVersion: String?
    var testStatus: GrokConnectionTestStatus = .idle
    var testErrorMessage: String?
    var pathMismatchNotice: String?

    var availableModels: [String] = []
    var modelsLoadError: String?
    var isLoadingModels = false

    private let settingsStore: SettingsStore
    private let pathResolver: GrokPathResolver
    private let onGrokResolved: (URL?, String?) -> Void
    private var launchResolvedPath: URL?
    private var launchVersion: String?

    init(
        settingsStore: SettingsStore,
        pathResolver: GrokPathResolver? = nil,
        onGrokResolved: @escaping (URL?, String?) -> Void
    ) {
        self.settingsStore = settingsStore
        self.pathResolver = pathResolver ?? GrokPathResolver(debugLogging: settingsStore.settings.debugLogging)
        self.onGrokResolved = onGrokResolved
        self.grokPathText = settingsStore.settings.grokPath
    }

    var displayVersion: String? {
        if let validatedVersion {
            return validatedVersion
        }

        let trimmedPath = grokPathText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let launchVersion,
           let launchResolvedPath,
           launchResolvedPath.path == trimmedPath {
            return launchVersion
        }

        return nil
    }

    var defaultCwd: String {
        get { settingsStore.settings.defaultCwd }
        set {
            settingsStore.settings.defaultCwd = newValue
            settingsStore.save()
        }
    }

    var defaultModel: String {
        get { settingsStore.settings.defaultModel }
        set {
            settingsStore.settings.defaultModel = newValue
            settingsStore.save()
        }
    }

    var autoApprove: Bool {
        get { settingsStore.settings.autoApprove }
        set {
            settingsStore.settings.autoApprove = newValue
            settingsStore.save()
        }
    }

    var useACP: Bool {
        get { settingsStore.settings.useACP }
        set {
            settingsStore.settings.useACP = newValue
            settingsStore.save()
        }
    }

    var debugLogging: Bool {
        get { settingsStore.settings.debugLogging }
        set {
            settingsStore.settings.debugLogging = newValue
            settingsStore.save()
        }
    }

    func bootstrap(launchResolvedPath: URL?, launchVersion: String?) async {
        self.launchResolvedPath = launchResolvedPath
        self.launchVersion = launchVersion

        let savedPath = settingsStore.settings.grokPath.trimmingCharacters(in: .whitespacesAndNewlines)
        grokPathText = savedPath

        if !savedPath.isEmpty, !pathResolver.isValidExecutable(at: savedPath) {
            if let detected = await pathResolver.detectDefault() {
                pathMismatchNotice =
                    "Saved path is invalid or missing. Showing auto-detected path — test connection to update."
                grokPathText = detected.path
            } else {
                pathMismatchNotice =
                    "Saved path is invalid or missing and no alternative was found."
            }
        } else if savedPath.isEmpty, let detected = await pathResolver.detectDefault() {
            grokPathText = detected.path
        }

        applyLaunchValidationIfMatching()

        if let launchResolvedPath, launchResolvedPath.path == grokPathText.trimmingCharacters(in: .whitespacesAndNewlines) {
            await loadModels(grokURL: launchResolvedPath)
        }
    }

    func browseForGrokBinary() {
        let panel = NSOpenPanel()
        panel.title = "Select Grok CLI Binary"
        panel.message = "Choose the grok executable on your system."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        grokPathText = url.path
        pathMismatchNotice = nil
        resetTestState()
    }

    func browseForDefaultCwd() {
        let panel = NSOpenPanel()
        panel.title = "Select Default Project Folder"
        panel.message = "Choose the working directory used for new chat sessions."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.treatsFilePackagesAsDirectories = false

        let currentPath = defaultCwd
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: currentPath, isDirectory: &isDirectory),
           isDirectory.boolValue {
            panel.directoryURL = URL(fileURLWithPath: currentPath, isDirectory: true)
        } else {
            panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Projects", isDirectory: true)
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaultCwd = url.path
    }

    func testConnection() async {
        let candidatePath = grokPathText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidatePath.isEmpty else {
            testStatus = .failed
            testErrorMessage = "Enter a path to the grok binary first."
            validatedVersion = nil
            return
        }

        let candidateURL = URL(fileURLWithPath: candidatePath)
        testStatus = .testing
        testErrorMessage = nil
        validatedVersion = nil

        do {
            let version = try await pathResolver.validate(at: candidateURL)
            validatedVersion = version
            testStatus = .succeeded
            pathMismatchNotice = nil

            settingsStore.settings.grokPath = candidatePath
            settingsStore.save()

            launchResolvedPath = candidateURL
            launchVersion = version
            onGrokResolved(candidateURL, version)
            await loadModels(grokURL: candidateURL)
        } catch let error as GrokPathResolverError {
            testStatus = .failed
            switch error {
            case .notExecutable:
                testErrorMessage = "Selected file is not executable."
            case .versionCheckFailed(let detail):
                testErrorMessage = detail
            }
        } catch {
            testStatus = .failed
            testErrorMessage = error.localizedDescription
        }
    }

    func loadModels(grokURL: URL) async {
        isLoadingModels = true
        modelsLoadError = nil
        defer { isLoadingModels = false }

        let service = GrokModelsService(grokURL: grokURL, debugLogging: settingsStore.settings.debugLogging)
        do {
            let models = try await service.fetchModels()
            availableModels = models

            if !models.contains(defaultModel), let first = models.first {
                defaultModel = first
            }
        } catch {
            modelsLoadError = error.localizedDescription
            if availableModels.isEmpty {
                availableModels = [settingsStore.settings.defaultModel]
            }
        }
    }

    func refreshModels(grokURL: URL?) async {
        guard let grokURL else {
            availableModels = [settingsStore.settings.defaultModel]
            modelsLoadError = "Configure the Grok CLI path first."
            return
        }
        await loadModels(grokURL: grokURL)
    }

    private func applyLaunchValidationIfMatching() {
        let trimmedPath = grokPathText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let launchResolvedPath,
              let launchVersion,
              launchResolvedPath.path == trimmedPath else {
            return
        }

        validatedVersion = launchVersion
        testStatus = .succeeded
    }

    private func resetTestState() {
        testStatus = .idle
        testErrorMessage = nil
        validatedVersion = nil
    }
}
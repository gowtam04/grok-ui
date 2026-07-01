import AppKit
import Foundation
import Observation

@Observable
@MainActor
final class SettingsViewModel {
    var grokPathText: String = ""
    var validatedVersion: String?
    var testStatus: TestStatus = .idle
    var testErrorMessage: String?
    var pathMismatchNotice: String?

    private let settingsStore: SettingsStore
    private let pathResolver: GrokPathResolver
    private let onGrokResolved: (URL?, String?) -> Void
    private var launchResolvedPath: URL?
    private var launchVersion: String?

    enum TestStatus: Equatable {
        case idle
        case testing
        case succeeded
        case failed
    }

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
        settingsStore.settings.defaultCwd
    }

    var defaultModel: String {
        settingsStore.settings.defaultModel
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

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
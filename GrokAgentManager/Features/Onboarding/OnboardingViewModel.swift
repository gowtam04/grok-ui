import AppKit
import Foundation
import Observation

enum OnboardingStep: Int, CaseIterable, Identifiable {
    case welcome
    case findGrok
    case signIn
    case defaultFolder
    case optionalAgent
    case done

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .findGrok: return "Find Grok"
        case .signIn: return "Sign In"
        case .defaultFolder: return "Project Folder"
        case .optionalAgent: return "First Agent"
        case .done: return "Ready"
        }
    }

    var icon: String {
        switch self {
        case .welcome: return "sparkles"
        case .findGrok: return "terminal"
        case .signIn: return "person.badge.key"
        case .defaultFolder: return "folder"
        case .optionalAgent: return "person.2"
        case .done: return "checkmark.circle"
        }
    }
}

@Observable
@MainActor
final class OnboardingViewModel {
    var currentStep: OnboardingStep = .welcome
    var grokPathText: String = ""
    var validatedVersion: String?
    var testStatus: GrokConnectionTestStatus = .idle
    var testErrorMessage: String?
    var defaultCwdText: String = ""
    var authActionInProgress = false
    var authErrorMessage: String?
    var skipAgentStep = true

    private let settingsStore: SettingsStore
    private let pathResolver: GrokPathResolver
    private let authService: GrokAuthService
    private let onGrokResolved: (URL?, String?) -> Void
    private let onAuthStateChanged: (AuthState) -> Void
    private let onComplete: () -> Void

    init(
        settingsStore: SettingsStore,
        authService: GrokAuthService,
        pathResolver: GrokPathResolver? = nil,
        onGrokResolved: @escaping (URL?, String?) -> Void,
        onAuthStateChanged: @escaping (AuthState) -> Void,
        onComplete: @escaping () -> Void
    ) {
        self.settingsStore = settingsStore
        self.authService = authService
        self.pathResolver = pathResolver ?? GrokPathResolver(debugLogging: settingsStore.settings.debugLogging)
        self.onGrokResolved = onGrokResolved
        self.onAuthStateChanged = onAuthStateChanged
        self.onComplete = onComplete
        self.grokPathText = settingsStore.settings.grokPath
        self.defaultCwdText = settingsStore.settings.defaultCwd
    }

    var steps: [OnboardingStep] { OnboardingStep.allCases }

    var progress: Double {
        Double(currentStep.rawValue + 1) / Double(steps.count)
    }

    var canAdvanceFromFindGrok: Bool {
        testStatus == .succeeded && validatedVersion != nil
    }

    var canAdvanceFromSignIn: Bool {
        isAuthenticated
    }

    var isAuthenticated: Bool {
        lastKnownAuthState.isAuthenticated
    }

    private(set) var lastKnownAuthState: AuthState = .unknown

    func bootstrap(launchResolvedPath: URL?, launchVersion: String?) async {
        if grokPathText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let detected = await pathResolver.detectDefault() {
            grokPathText = detected.path
        }

        if let launchResolvedPath,
           let launchVersion,
           launchResolvedPath.path == grokPathText.trimmingCharacters(in: .whitespacesAndNewlines) {
            validatedVersion = launchVersion
            testStatus = .succeeded
        }

        await authService.setGrokURL(launchResolvedPath)
        await refreshAuth()
    }

    func updateAuthState(_ state: AuthState) {
        lastKnownAuthState = state
    }

    func browseForGrokBinary() {
        let panel = NSOpenPanel()
        panel.title = "Select Grok CLI Binary"
        panel.message = "Choose the grok executable on your system."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        grokPathText = url.path
        testStatus = .idle
        testErrorMessage = nil
        validatedVersion = nil
    }

    func testGrokConnection() async {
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

            settingsStore.settings.grokPath = candidatePath
            settingsStore.save()

            await authService.setGrokURL(candidateURL)
            onGrokResolved(candidateURL, version)
            await refreshAuth()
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

    func signIn() async {
        authActionInProgress = true
        authErrorMessage = nil
        defer { authActionInProgress = false }

        do {
            try await authService.login()
            await refreshAuth()
        } catch let error as GrokAuthServiceError {
            switch error {
            case .grokNotConfigured:
                authErrorMessage = "Configure the Grok CLI path first."
            case .loginFailed(let message):
                authErrorMessage = message
            case .logoutFailed:
                authErrorMessage = "Sign in failed."
            }
        } catch {
            authErrorMessage = error.localizedDescription
        }
    }

    func refreshAuth() async {
        let state = await authService.checkAuth()
        lastKnownAuthState = state
        onAuthStateChanged(state)
    }

    func browseForDefaultFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Default Project Folder"
        panel.message = "Choose where new Grok sessions should start."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        let existing = defaultCwdText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !existing.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: existing, isDirectory: true)
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaultCwdText = url.path
    }

    func saveDefaultFolder() {
        let trimmed = defaultCwdText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        settingsStore.settings.defaultCwd = trimmed
        settingsStore.save()
    }

    func goBack() {
        guard let previous = OnboardingStep(rawValue: currentStep.rawValue - 1) else { return }
        currentStep = previous
    }

    func goForward() {
        switch currentStep {
        case .welcome:
            currentStep = .findGrok
        case .findGrok:
            guard canAdvanceFromFindGrok else { return }
            currentStep = .signIn
        case .signIn:
            if isAuthenticated {
                currentStep = .defaultFolder
            }
        case .defaultFolder:
            saveDefaultFolder()
            currentStep = skipAgentStep ? .done : .optionalAgent
        case .optionalAgent:
            currentStep = .done
        case .done:
            completeSetup()
        }
    }

    func skipCurrentStep() {
        switch currentStep {
        case .optionalAgent:
            currentStep = .done
        default:
            break
        }
    }

    func completeSetup() {
        settingsStore.settings.hasCompletedSetup = true
        settingsStore.save()
        onComplete()
    }
}

private extension AuthState {
    var isAuthenticated: Bool {
        if case .authenticated = self { return true }
        return false
    }
}
import AppKit
import Foundation
import GrokDomain
import GrokStorage

/// First-run wizard steps: find grok → auth → default folder.
@MainActor
@Observable
final class SetupWizardModel {
    enum Step: Int, CaseIterable, Identifiable {
        case welcome
        case findGrok
        case signIn
        case defaultFolder
        case done

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .welcome: return "Welcome"
            case .findGrok: return "Find grok"
            case .signIn: return "Sign in"
            case .defaultFolder: return "Default folder"
            case .done: return "Ready"
            }
        }
    }

    var step: Step = .welcome
    var grokPath: String = ""
    var grokVersion: String?
    var pathError: String?
    var isBusy = false
    var defaultCwd: String = PreferencesStore.resolvedDefaultCwd()
    var authSnapshot: AuthSnapshot = AuthSnapshot(
        status: .checking,
        detailMessage: nil,
        checkedAt: Date(),
        usernameOrHint: nil
    )
    var authError: String?

    private let services: AppServices

    init(services: AppServices) {
        self.services = services
        let s = services.settings
        grokPath = s.grokBinaryPath ?? ""
        defaultCwd = s.defaultCwd
    }

    var canContinueFromGrok: Bool {
        grokVersion != nil && pathError == nil
    }

    var isAuthenticated: Bool {
        authSnapshot.status == .authenticated
    }

    func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
    }

    func back() {
        guard let prev = Step(rawValue: step.rawValue - 1) else { return }
        step = prev
    }

    func detectGrok() async {
        isBusy = true
        pathError = nil
        defer { isBusy = false }
        do {
            // Prefer typed path when present.
            if !grokPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let version = try await services.validateGrokPath(grokPath)
                grokVersion = version.raw
            } else {
                let resolved = try await services.resolveGrokPath()
                grokPath = resolved.path
                grokVersion = resolved.version.raw
            }
            var s = services.settings
            s.grokBinaryPath = grokPath
            services.settings = s
        } catch {
            grokVersion = nil
            pathError = error.localizedDescription
        }
    }

    func browseGrok() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        panel.message = "Select the grok binary"
        if panel.runModal() == .OK, let url = panel.url {
            grokPath = url.path
            Task { await detectGrok() }
        }
    }

    func refreshAuth() async {
        authSnapshot = await services.checkAuth()
    }

    func login() async {
        isBusy = true
        authError = nil
        defer { isBusy = false }
        let path = grokPath.isEmpty ? (await services.currentGrokPath() ?? "") : grokPath
        guard !path.isEmpty else {
            authError = "Find grok before signing in."
            return
        }
        do {
            try await services.makeAuthService(grokPath: path).login()
            await refreshAuth()
        } catch {
            authError = error.localizedDescription
            await refreshAuth()
        }
    }

    func pickFolder() {
        let picked = FolderPicker.pickFolder(
            message: "Choose your default project folder",
            startingDirectory: defaultCwd
        )
        guard let picked else { return }
        defaultCwd = picked
    }

    func complete() {
        var s = services.settings
        let path = grokPath.trimmingCharacters(in: .whitespacesAndNewlines)
        s.grokBinaryPath = path.isEmpty ? nil : path
        s.defaultCwd = defaultCwd
        s.lastFolderPickerPath = defaultCwd
        s.setupCompleted = true
        services.settings = s
        step = .done
    }
}

import AppKit
import Foundation
import GrokAgentFiles
import GrokBridge
import GrokDomain
import GrokStorage

/// Settings form + path test + login/logout + preference toggles.
@MainActor
@Observable
final class SettingsModel {
    var grokBinaryPath: String = ""
    var defaultCwd: String = ""
    var defaultModel: String = ""
    var defaultAgentName: String = ""
    var autoApproveTools: Bool = true
    var useAcpStdio: Bool = true
    var debugLogging: Bool = false

    var grokVersionLabel: String = "—"
    var pathTestStatus: String?
    var pathTestSucceeded = false
    var isTestingPath = false
    var isAuthBusy = false
    var authSnapshot: AuthSnapshot = AuthSnapshot(
        status: .checking,
        detailMessage: nil,
        checkedAt: Date(),
        usernameOrHint: nil
    )
    var availableModels: [String] = []
    var availableAgentNames: [String] = []
    var formError: String?

    private let services: AppServices

    init(services: AppServices) {
        self.services = services
        reloadFromStore()
    }

    func reloadFromStore() {
        let s = services.settings
        grokBinaryPath = s.grokBinaryPath ?? ""
        defaultCwd = s.defaultCwd
        defaultModel = s.defaultModel ?? ""
        defaultAgentName = s.defaultAgentName ?? ""
        autoApproveTools = s.autoApproveTools
        useAcpStdio = s.useAcpStdio
        debugLogging = s.debugLogging
    }

    /// Persist editable fields to PreferencesStore.
    func commit() {
        var s = services.settings
        let path = grokBinaryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        s.grokBinaryPath = path.isEmpty ? nil : path
        s.defaultCwd = defaultCwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? PreferencesStore.resolvedDefaultCwd()
            : defaultCwd
        s.defaultModel = optional(defaultModel)
        s.defaultAgentName = optional(defaultAgentName)
        s.autoApproveTools = autoApproveTools
        s.useAcpStdio = useAcpStdio
        s.debugLogging = debugLogging
        services.settings = s
    }

    // MARK: - Path

    func browseBinary() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        panel.message = "Select the grok binary"
        panel.directoryURL = URL(fileURLWithPath: "/usr/local/bin")
        if panel.runModal() == .OK, let url = panel.url {
            grokBinaryPath = url.path
            commit()
        }
    }

    func pickDefaultFolder() {
        let picked = FolderPicker.pickFolder(
            message: "Default project folder for new sessions",
            startingDirectory: defaultCwd
        )
        guard let picked else { return }
        defaultCwd = picked
        var s = services.settings
        s.lastFolderPickerPath = picked
        services.settings = s
        commit()
    }

    func testPath() async {
        isTestingPath = true
        pathTestStatus = nil
        pathTestSucceeded = false
        defer { isTestingPath = false }

        let path = grokBinaryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let version: GrokVersion
            if path.isEmpty {
                let resolved = try await services.resolveGrokPath()
                grokBinaryPath = resolved.path
                version = resolved.version
            } else {
                version = try await services.validateGrokPath(path)
            }
            grokVersionLabel = version.raw
            pathTestStatus = "OK · \(version.raw)"
            pathTestSucceeded = true
            commit()
        } catch {
            pathTestSucceeded = false
            pathTestStatus = error.localizedDescription
            grokVersionLabel = "—"
        }
    }

    func detectPath() async {
        grokBinaryPath = ""
        commit()
        await testPath()
    }

    // MARK: - Auth

    func refreshAuth() async {
        authSnapshot = AuthSnapshot(
            status: .checking,
            detailMessage: nil,
            checkedAt: Date(),
            usernameOrHint: nil
        )
        authSnapshot = await services.checkAuth()
    }

    func login() async {
        isAuthBusy = true
        formError = nil
        defer { isAuthBusy = false }
        guard let path = await services.currentGrokPath() else {
            formError = "Resolve grok path before signing in."
            return
        }
        do {
            try await services.makeAuthService(grokPath: path).login()
            await refreshAuth()
        } catch {
            formError = error.localizedDescription
            await refreshAuth()
        }
    }

    func logout() async {
        isAuthBusy = true
        formError = nil
        defer { isAuthBusy = false }
        guard let path = await services.currentGrokPath() else {
            formError = "Resolve grok path before signing out."
            return
        }
        do {
            try await services.makeAuthService(grokPath: path).logout()
            await refreshAuth()
        } catch {
            formError = error.localizedDescription
            await refreshAuth()
        }
    }

    // MARK: - Inventory helpers

    func refreshInventoryOptions(projectCwd: String?) async {
        do {
            let snapshot = try await services.inspect(cwd: projectCwd)
            availableModels = snapshot.models.map(\.id)
            let agents = try await services.agentRepository.listMerged(
                inspectAgents: snapshot.agents
                    .filter { $0.domainSource == .builtIn }
                    .map { InspectAgentSummary(name: $0.name, description: $0.description) },
                projectCwd: projectCwd
            )
            availableAgentNames = agents.map(\.name)
        } catch {
            // Soft-fail; dropdowns stay empty/free text.
        }
    }

    private func optional(_ value: String) -> String? {
        let t = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

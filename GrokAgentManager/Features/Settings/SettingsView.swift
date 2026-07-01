import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AgentStore.self) private var agentStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator
    @Environment(\.grokAuthService) private var authService

    @State private var viewModel: SettingsViewModel?
    @State private var authActionInProgress = false
    @State private var authActionError: String?
    @State private var isAdvancedExpanded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                grokCLISection

                authSection

                defaultsSection

                agentBehaviorSection

                advancedSection
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppColors.background)
        .task {
            if viewModel == nil {
                viewModel = SettingsViewModel(
                    settingsStore: settingsStore,
                    onGrokResolved: { url, version in
                        Task {
                            await runtimeCoordinator.applyGrokResolved(
                                url: url,
                                version: version,
                                settingsStore: settingsStore,
                                appState: appState,
                                agentStore: agentStore,
                                authService: authService
                            )
                        }
                    }
                )
            }

            await viewModel?.bootstrap(
                launchResolvedPath: appState.resolvedGrokPath,
                launchVersion: appState.grokVersion
            )
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Settings")
                .font(AppTypography.largeTitle())
                .foregroundStyle(.primary)

            Text("Configure the Grok CLI bridge and session defaults.")
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)
        }
    }

    // MARK: - Grok CLI

    @ViewBuilder
    private var grokCLISection: some View {
        if let viewModel {
            SettingsSectionCard(title: "Grok CLI", icon: "terminal") {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Binary path")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                            .textCase(.uppercase)
                            .tracking(0.6)

                        HStack(spacing: 10) {
                            TextField("~/.grok/bin/grok", text: Bindable(viewModel).grokPathText)
                                .textFieldStyle(.plain)
                                .font(AppTypography.mono(13))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppColors.codeBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(AppColors.separator, lineWidth: 1)
                                }

                            Button("Browse…") {
                                viewModel.browseForGrokBinary()
                            }
                            .buttonStyle(SettingsSecondaryButtonStyle())
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            Task { await viewModel.testConnection() }
                        } label: {
                            HStack(spacing: 6) {
                                if viewModel.testStatus == .testing {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text(viewModel.testStatus == .testing ? "Testing…" : "Test Connection")
                            }
                        }
                        .buttonStyle(SettingsPrimaryButtonStyle())
                        .disabled(viewModel.testStatus == .testing)

                        if let version = viewModel.displayVersion {
                            Label(version, systemImage: "checkmark.seal.fill")
                                .font(AppTypography.mono(12))
                                .foregroundStyle(Color.green.opacity(0.85))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }

                    if let notice = viewModel.pathMismatchNotice {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(AppColors.accent)
                            Text(notice)
                                .font(AppTypography.caption())
                                .foregroundStyle(AppColors.secondaryText)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColors.accent.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if let error = viewModel.testErrorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(AppTypography.caption())
                                .foregroundStyle(AppColors.secondaryText)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    Text("Path is saved only after a successful connection test.")
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText.opacity(0.8))
                }
            }
        }
    }

    // MARK: - Auth

    private var authSection: some View {
        SettingsSectionCard(title: "Authentication", icon: "person.badge.key") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Login status")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                        Text(authStatusTitle)
                            .font(AppTypography.body())
                    }

                    Spacer()

                    authStatusBadge
                }

                if let authActionError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(authActionError)
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                HStack(spacing: 12) {
                    if isAuthenticated {
                        Button {
                            Task { await signOut() }
                        } label: {
                            HStack(spacing: 6) {
                                if authActionInProgress {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text(authActionInProgress ? "Signing out…" : "Sign Out")
                            }
                        }
                        .buttonStyle(SettingsSecondaryButtonStyle())
                        .disabled(authActionInProgress || !appState.grokFound)
                    } else {
                        Button {
                            Task { await signIn() }
                        } label: {
                            HStack(spacing: 6) {
                                if authActionInProgress {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text(authActionInProgress ? "Waiting for browser…" : "Sign In")
                            }
                        }
                        .buttonStyle(SettingsPrimaryButtonStyle())
                        .disabled(authActionInProgress || !appState.grokFound)
                    }

                    Button {
                        Task { await refreshAuthState() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SettingsSecondaryButtonStyle())
                    .disabled(authActionInProgress || !appState.grokFound)
                }
            }
        }
    }

    @ViewBuilder
    private var authStatusBadge: some View {
        switch appState.authState {
        case .authenticated:
            Label("Signed in", systemImage: "checkmark.circle.fill")
                .font(AppTypography.callout())
                .foregroundStyle(Color.green.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.green.opacity(0.12))
                .clipShape(Capsule())
        case .notAuthenticated:
            Label("Not signed in", systemImage: "person.crop.circle.badge.xmark")
                .font(AppTypography.callout())
                .foregroundStyle(Color.orange.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.12))
                .clipShape(Capsule())
        case .checking:
            Label("Checking…", systemImage: "arrow.triangle.2.circlepath")
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppColors.accent.opacity(0.12))
                .clipShape(Capsule())
        case .error:
            Label("Error", systemImage: "exclamationmark.triangle.fill")
                .font(AppTypography.callout())
                .foregroundStyle(.red.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.12))
                .clipShape(Capsule())
        case .unknown:
            Label("Unknown", systemImage: "questionmark.circle")
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppColors.codeBackground)
                .clipShape(Capsule())
        }
    }

    private var authStatusTitle: String {
        switch appState.authState {
        case .authenticated(let version):
            return version
        case .notAuthenticated:
            return "Sign in to use Grok chat"
        case .checking:
            return "Checking authentication…"
        case .error(let message):
            return message
        case .unknown:
            return "Unknown"
        }
    }

    private var isAuthenticated: Bool {
        if case .authenticated = appState.authState { return true }
        return false
    }

    // MARK: - Defaults

    @ViewBuilder
    private var defaultsSection: some View {
        if let viewModel {
            SettingsSectionCard(title: "Defaults", icon: "slider.horizontal.3") {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Default project folder")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                            .textCase(.uppercase)
                            .tracking(0.6)

                        HStack(spacing: 10) {
                            Text(viewModel.defaultCwd)
                                .font(AppTypography.mono(12))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppColors.codeBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(AppColors.separator, lineWidth: 1)
                                }

                            Button("Browse…") {
                                viewModel.browseForDefaultCwd()
                            }
                            .buttonStyle(SettingsSecondaryButtonStyle())
                        }

                        Text("Pre-fills the working directory for new sessions.")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText.opacity(0.8))
                    }

                    Divider()
                        .overlay(AppColors.separator)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Default model")
                                .font(AppTypography.caption())
                                .foregroundStyle(AppColors.secondaryText)
                                .textCase(.uppercase)
                                .tracking(0.6)

                            Spacer()

                            if viewModel.isLoadingModels {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.75)
                            } else {
                                Button {
                                    Task {
                                        await viewModel.refreshModels(grokURL: appState.resolvedGrokPath)
                                    }
                                } label: {
                                    Label("Refresh", systemImage: "arrow.clockwise")
                                        .font(AppTypography.caption())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(AppColors.accent)
                                .disabled(!appState.grokFound)
                            }
                        }

                        Picker("Default model", selection: Bindable(viewModel).defaultModel) {
                            ForEach(viewModel.availableModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppColors.codeBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(AppColors.separator, lineWidth: 1)
                        }
                        .disabled(viewModel.availableModels.isEmpty)

                        if let modelsLoadError = viewModel.modelsLoadError {
                            Text(modelsLoadError)
                                .font(AppTypography.caption())
                                .foregroundStyle(.orange)
                        } else {
                            Text("Loaded from grok models. Applies to new sessions only.")
                                .font(AppTypography.caption())
                                .foregroundStyle(AppColors.secondaryText.opacity(0.8))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Agent Behavior

    @ViewBuilder
    private var agentBehaviorSection: some View {
        if let viewModel {
            SettingsSectionCard(title: "Agent Behavior", icon: "wand.and.stars") {
                VStack(alignment: .leading, spacing: 14) {
                    SettingsToggleRow(
                        title: "Auto-approve tools",
                        subtitle: "Pass --always-approve to grok. Disable to approve each tool call.",
                        isOn: Bindable(viewModel).autoApprove
                    )
                    .onChange(of: viewModel.autoApprove) { _, newValue in
                        runtimeCoordinator.sessionDependencies.syncSettings(settingsStore.settings)
                    }
                }
            }
        }
    }

    // MARK: - Advanced

    @ViewBuilder
    private var advancedSection: some View {
        if let viewModel {
            SettingsSectionCard(title: "Advanced", icon: "gearshape.2") {
                DisclosureGroup(isExpanded: $isAdvancedExpanded) {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: "Use ACP stdio",
                            subtitle: "When off, falls back to headless streaming-json mode.",
                            isOn: Bindable(viewModel).useACP
                        )

                        Divider()
                            .overlay(AppColors.separator)

                        SettingsToggleRow(
                            title: "Debug logging",
                            subtitle: "Print grok subprocess stdout/stderr to the Xcode console.",
                            isOn: Bindable(viewModel).debugLogging
                        )

                        Text("Transport and logging changes take effect on the next session.")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText.opacity(0.75))
                    }
                    .padding(.top, 8)
                } label: {
                    Text("Show transport and logging options")
                        .font(AppTypography.callout())
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
        }
    }

    // MARK: - Auth Actions

    private func refreshAuthState() async {
        guard appState.grokFound else { return }
        authActionError = nil
        await runtimeCoordinator.runAuthCheck(authService: authService, appState: appState)
    }

    private func signIn() async {
        authActionInProgress = true
        authActionError = nil
        runtimeCoordinator.mirrorAuthState(.checking, appState: appState)
        defer { authActionInProgress = false }

        do {
            try await authService.login()
            await refreshAuthState()
        } catch let error as GrokAuthServiceError {
            switch error {
            case .grokNotConfigured:
                authActionError = "Configure the Grok CLI path first."
                runtimeCoordinator.mirrorAuthState(
                    .error("Grok CLI is not configured."),
                    appState: appState
                )
            case .loginFailed(let message):
                authActionError = message
                runtimeCoordinator.mirrorAuthState(.error(message), appState: appState)
            case .logoutFailed:
                authActionError = "Sign in failed."
                runtimeCoordinator.mirrorAuthState(.notAuthenticated, appState: appState)
            }
        } catch {
            authActionError = error.localizedDescription
            runtimeCoordinator.mirrorAuthState(.error(error.localizedDescription), appState: appState)
        }
    }

    private func signOut() async {
        authActionInProgress = true
        authActionError = nil
        defer { authActionInProgress = false }

        do {
            try await authService.logout()
            runtimeCoordinator.mirrorAuthState(.notAuthenticated, appState: appState)
        } catch let error as GrokAuthServiceError {
            switch error {
            case .logoutFailed(let message):
                authActionError = message
            default:
                authActionError = "Sign out failed."
            }
        } catch {
            authActionError = error.localizedDescription
        }
    }
}

// MARK: - Components

private struct SettingsSectionCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColors.accent)

                Text(title)
                    .font(AppTypography.headline())
            }

            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }
}

private struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(AppTypography.body())

                Text(subtitle)
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
        .toggleStyle(.switch)
    }
}

private struct SettingsPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppColors.accent.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct SettingsSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppColors.codeBackground.opacity(configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }
    }
}
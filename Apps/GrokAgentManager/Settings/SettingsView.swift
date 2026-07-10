import SwiftUI
import GrokDomain

/// Grouped settings form: path, auth, defaults, advanced toggles.
struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Bindable var model: SettingsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                generalSection
                authSection
                agentBehaviorSection
                advancedSection
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            model.reloadFromStore()
            await model.testPath()
            await model.refreshAuth()
            await model.refreshInventoryOptions(projectCwd: appModel.chat.cwd)
        }
        .onChange(of: model.autoApproveTools) { _, _ in model.commit() }
        .onChange(of: model.useAcpStdio) { _, _ in model.commit() }
        .onChange(of: model.debugLogging) { _, _ in model.commit() }
        .onChange(of: model.defaultModel) { _, _ in model.commit() }
        .onChange(of: model.defaultAgentName) { _, _ in model.commit() }
        .onChange(of: model.defaultCwd) { _, _ in model.commit() }
        .onChange(of: model.grokBinaryPath) { _, _ in
            // Debounced path commit without re-testing on every keystroke.
            model.commit()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Settings")
                .font(.title2.weight(.semibold))
            Text("Binary path, authentication, and session defaults")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Sections

    private var generalSection: some View {
        settingsCard(title: "General", systemImage: "gearshape.2") {
            VStack(alignment: .leading, spacing: 14) {
                labeled("grok binary path") {
                    HStack(spacing: 8) {
                        TextField("Auto-detect", text: $model.grokBinaryPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                        Button("Browse…") { model.browseBinary() }
                        Button("Test") {
                            Task { await model.testPath() }
                        }
                        .disabled(model.isTestingPath)
                        Button("Detect") {
                            Task { await model.detectPath() }
                        }
                        .disabled(model.isTestingPath)
                    }
                }

                HStack(spacing: 16) {
                    statusPill(
                        ok: model.pathTestSucceeded,
                        text: model.pathTestStatus ?? "Not tested"
                    )
                    Label {
                        Text(model.grokVersionLabel)
                            .font(.caption.weight(.medium).monospaced())
                            .textSelection(.enabled)
                    } icon: {
                        Image(systemName: "tag")
                            .font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                    .help("grok CLI version from `grok --version`")
                    .accessibilityLabel("Grok version \(model.grokVersionLabel)")
                }

                labeled("Default project folder") {
                    HStack(spacing: 8) {
                        TextField("~/Projects", text: $model.defaultCwd)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                        Button("Choose…") { model.pickDefaultFolder() }
                    }
                }

                labeled("Default model") {
                    if model.availableModels.isEmpty {
                        TextField("optional", text: $model.defaultModel)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        Picker("Default model", selection: $model.defaultModel) {
                            Text("None").tag("")
                            ForEach(model.availableModels, id: \.self) { id in
                                Text(id).tag(id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                }
            }
        }
    }

    private var authSection: some View {
        settingsCard(title: "Authentication", systemImage: "person.badge.key") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    authStatusDot
                    VStack(alignment: .leading, spacing: 2) {
                        Text(authTitle)
                            .font(.body.weight(.medium))
                        if let detail = model.authSnapshot.detailMessage {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let user = model.authSnapshot.usernameOrHint {
                            Text(user)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if model.authSnapshot.status == .checking || model.isAuthBusy {
                        ProgressView().controlSize(.small)
                    }
                    Button("Refresh") {
                        Task { await model.refreshAuth() }
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await model.login()
                            appModel.authSnapshot = model.authSnapshot
                        }
                    } label: {
                        Label("Sign in", systemImage: "arrow.right.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isAuthBusy)

                    Button {
                        Task {
                            await model.logout()
                            appModel.authSnapshot = model.authSnapshot
                        }
                    } label: {
                        Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .disabled(model.isAuthBusy)
                }

                Text("Uses `grok login` / `grok logout`. The app never stores API keys.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                if let formError = model.formError {
                    Text(formError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var agentBehaviorSection: some View {
        settingsCard(title: "Agent behavior", systemImage: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Auto-approve tools", isOn: $model.autoApproveTools)
                Text("When on, passes --always-approve (matches grok defaults).")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                labeled("Default agent") {
                    if model.availableAgentNames.isEmpty {
                        TextField("optional", text: $model.defaultAgentName)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        Picker("Default agent", selection: $model.defaultAgentName) {
                            Text("None").tag("")
                            ForEach(model.availableAgentNames, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                }
            }
        }
    }

    private var advancedSection: some View {
        settingsCard(title: "Advanced", systemImage: "wrench.and.screwdriver") {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Use ACP stdio", isOn: $model.useAcpStdio)
                Text("When off, force streaming-json fallback for every session.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Toggle("Debug logging", isOn: $model.debugLogging)
                Text("When on, append grok process I/O to Application Support logs (phase 9 polish).")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Helpers

    private func settingsCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(.primary)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                }
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func statusPill(ok: Bool, text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(ok ? Color.green : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                Capsule().fill((ok ? Color.green : Color.primary).opacity(0.1))
            }
    }

    private var authStatusDot: some View {
        Circle()
            .fill(authColor)
            .frame(width: 10, height: 10)
    }

    private var authColor: Color {
        switch model.authSnapshot.status {
        case .authenticated: return .green
        case .notAuthenticated: return .orange
        case .checking: return .secondary
        case .error: return .red
        }
    }

    private var authTitle: String {
        switch model.authSnapshot.status {
        case .authenticated: return "Signed in"
        case .notAuthenticated: return "Not signed in"
        case .checking: return "Checking authentication…"
        case .error: return "Auth check failed"
        }
    }
}

#Preview {
    SettingsView(model: SettingsModel(services: AppServices()))
        .environment(AppModel())
        .frame(width: 800, height: 700)
        .preferredColorScheme(.dark)
}

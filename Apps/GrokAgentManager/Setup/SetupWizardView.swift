import SwiftUI
import GrokDomain

/// Full-window first-run flow when `!setupCompleted`.
struct SetupWizardView: View {
    @Bindable var model: SetupWizardModel
    var onFinished: () -> Void

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                stepHeader
                Divider().opacity(0.4)
                stepBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().opacity(0.4)
                footer
            }
            .frame(maxWidth: 640)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 40, y: 18)
            }
            .padding(40)
        }
        .frame(minWidth: 720, minHeight: 520)
    }

    private var background: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [
                    Color.accentColor.opacity(0.18),
                    Color.clear,
                ],
                center: .topLeading,
                startRadius: 40,
                endRadius: 520
            )
            RadialGradient(
                colors: [
                    Color.purple.opacity(0.12),
                    Color.clear,
                ],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }

    private var stepHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Grok Agent Manager", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Text("Step \(model.step.rawValue + 1) of \(SetupWizardModel.Step.allCases.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ProgressView(
                value: Double(model.step.rawValue + 1),
                total: Double(SetupWizardModel.Step.allCases.count)
            )
            .progressViewStyle(.linear)
            Text(model.step.title)
                .font(.title2.weight(.semibold))
        }
        .padding(24)
    }

    @ViewBuilder
    private var stepBody: some View {
        switch model.step {
        case .welcome:
            welcomeBody
        case .findGrok:
            findGrokBody
        case .signIn:
            signInBody
        case .defaultFolder:
            folderBody
        case .done:
            doneBody
        }
    }

    private var welcomeBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A local developer console for Grok agents.")
                .font(.title3)
            Text("This app talks only to the grok CLI on your Mac — no API keys, no cloud proxy. You’ll confirm the binary, sign in with Grok OAuth, and pick a default project folder.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(24)
    }

    private var findGrokBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Locate the grok CLI")
                .font(.headline)
            Text("GUI apps don’t inherit your shell PATH. We’ll check common install locations and let you pick a binary.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Path to grok", text: $model.grokPath)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button("Browse…") { model.browseGrok() }
                Button("Detect") {
                    Task { await model.detectGrok() }
                }
                .disabled(model.isBusy)
            }

            if model.isBusy {
                ProgressView("Checking…").controlSize(.small)
            }
            if let version = model.grokVersion {
                Label("Found · \(version)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            }
            if let pathError = model.pathError {
                Text(pathError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(24)
        .task {
            if model.grokVersion == nil {
                await model.detectGrok()
            }
        }
    }

    private var signInBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in with Grok")
                .font(.headline)
            Text("Authentication runs through `grok login` (browser OAuth). Credentials stay in ~/.grok — this app never stores tokens.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Circle()
                    .fill(model.isAuthenticated ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)
                Text(model.isAuthenticated ? "Signed in" : "Not signed in")
                    .font(.body.weight(.medium))
                if let user = model.authSnapshot.usernameOrHint {
                    Text(user)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Button {
                    Task { await model.login() }
                } label: {
                    Label("Sign in", systemImage: "arrow.right.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy)

                Button("Refresh") {
                    Task { await model.refreshAuth() }
                }
                .disabled(model.isBusy)
            }

            if let authError = model.authError {
                Text(authError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(24)
        .task { await model.refreshAuth() }
    }

    private var folderBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Default project folder")
                .font(.headline)
            Text("New sessions start here. You can still pick a different folder per chat.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(model.defaultCwd)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    }
                Button("Choose…") { model.pickFolder() }
            }
            Spacer()
        }
        .padding(24)
    }

    private var doneBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("You’re ready", systemImage: "checkmark.seal.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.green)
            Text("Open a new session, pick a project if needed, and ask Grok to build something.")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
    }

    private var footer: some View {
        HStack {
            if model.step != .welcome && model.step != .done {
                Button("Back") { model.back() }
            }
            Spacer()
            switch model.step {
            case .welcome:
                Button("Get started") { model.advance() }
                    .buttonStyle(.borderedProminent)
            case .findGrok:
                Button("Continue") {
                    Task {
                        if model.grokVersion == nil {
                            await model.detectGrok()
                        }
                        if model.canContinueFromGrok {
                            model.advance()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canContinueFromGrok && model.pathError != nil && model.isBusy)
            case .signIn:
                Button(model.isAuthenticated ? "Continue" : "Skip for now") {
                    model.advance()
                }
                .buttonStyle(.borderedProminent)
            case .defaultFolder:
                Button("Finish") {
                    model.complete()
                }
                .buttonStyle(.borderedProminent)
            case .done:
                Button("Open Grok Agent Manager") {
                    onFinished()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }
}

#Preview {
    SetupWizardView(model: SetupWizardModel(services: AppServices()), onFinished: {})
        .preferredColorScheme(.dark)
}

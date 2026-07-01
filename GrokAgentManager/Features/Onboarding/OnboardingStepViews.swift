import SwiftUI

// MARK: - Welcome

struct OnboardingWelcomeStep: View {
    var body: some View {
        OnboardingStepContainer(
            eyebrow: "Grok Agent Manager",
            title: "Your local Grok command center",
            subtitle: "A native macOS app that talks to the Grok CLI — no API keys, no cloud config. Everything runs through your existing grok installation."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                OnboardingFeatureRow(
                    icon: "terminal.fill",
                    title: "CLI-native",
                    detail: "Uses your installed grok binary for chat, agents, and tools."
                )
                OnboardingFeatureRow(
                    icon: "lock.shield.fill",
                    title: "OAuth sign-in",
                    detail: "Authenticate once via grok login — credentials stay in ~/.grok/auth.json."
                )
                OnboardingFeatureRow(
                    icon: "folder.fill",
                    title: "Project-aware",
                    detail: "Pick a working directory per session so Grok has full repo context."
                )
            }
            .padding(.top, 8)
        }
    }
}

// MARK: - Find Grok

struct OnboardingFindGrokStep: View {
    @Bindable var viewModel: OnboardingViewModel

    var body: some View {
        OnboardingStepContainer(
            eyebrow: "Step 1",
            title: "Locate your Grok CLI",
            subtitle: "GUI apps don't inherit your shell PATH. We'll find grok or let you pick it manually, then verify with grok --version."
        ) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Binary path")
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText)
                        .textCase(.uppercase)
                        .tracking(0.6)

                    HStack(spacing: 10) {
                        TextField("~/.grok/bin/grok", text: $viewModel.grokPathText)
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
                        .buttonStyle(OnboardingSecondaryButtonStyle())
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        Task { await viewModel.testGrokConnection() }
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
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                    .disabled(viewModel.testStatus == .testing)

                    if let version = viewModel.validatedVersion {
                        Label(version, systemImage: "checkmark.seal.fill")
                            .font(AppTypography.mono(11))
                            .foregroundStyle(Color.green.opacity(0.9))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.green.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }

                if let error = viewModel.testErrorMessage {
                    OnboardingInlineNotice(
                        icon: "exclamationmark.triangle.fill",
                        tint: .orange,
                        message: error
                    )
                }
            }
        }
    }
}

// MARK: - Sign In

struct OnboardingSignInStep: View {
    @Bindable var viewModel: OnboardingViewModel

    var body: some View {
        OnboardingStepContainer(
            eyebrow: "Step 2",
            title: "Sign in to Grok",
            subtitle: "We'll launch grok login in the background. Your browser opens for OAuth — no API keys are stored in this app."
        ) {
            VStack(alignment: .leading, spacing: 20) {
                OnboardingAuthStatusCard(state: viewModel.lastKnownAuthState)

                if let error = viewModel.authErrorMessage {
                    OnboardingInlineNotice(
                        icon: "xmark.octagon.fill",
                        tint: .red,
                        message: error
                    )
                }

                HStack(spacing: 12) {
                    if !viewModel.isAuthenticated {
                        Button {
                            Task { await viewModel.signIn() }
                        } label: {
                            HStack(spacing: 6) {
                                if viewModel.authActionInProgress {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                }
                                Text(viewModel.authActionInProgress ? "Waiting for browser…" : "Sign In with Grok")
                            }
                        }
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                        .disabled(viewModel.authActionInProgress || viewModel.testStatus != .succeeded)
                    }

                    Button {
                        Task { await viewModel.refreshAuth() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
                    .disabled(viewModel.authActionInProgress)
                }

                Text("Install the CLI from x.ai/cli if you haven't already.")
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText.opacity(0.8))
            }
        }
    }
}

// MARK: - Default Folder

struct OnboardingDefaultFolderStep: View {
    @Bindable var viewModel: OnboardingViewModel

    var body: some View {
        OnboardingStepContainer(
            eyebrow: "Step 3",
            title: "Choose a default project folder",
            subtitle: "New chat sessions start here. You can change the folder per session later."
        ) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AppColors.accent)
                        .frame(width: 36, height: 36)
                        .background(AppColors.accent.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    TextField("~/Projects", text: $viewModel.defaultCwdText)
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
                        viewModel.browseForDefaultFolder()
                    }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
                }
            }
        }
    }
}

// MARK: - Optional Agent

struct OnboardingOptionalAgentStep: View {
    var onOpenAgents: () -> Void
    var onSkip: () -> Void

    var body: some View {
        OnboardingStepContainer(
            eyebrow: "Optional",
            title: "Create your first agent",
            subtitle: "Agents are markdown profiles in ~/.grok/agents. You can skip this and set one up later from the Agents tab."
        ) {
            VStack(alignment: .leading, spacing: 16) {
                OnboardingFeatureRow(
                    icon: "person.crop.circle.badge.plus",
                    title: "Custom personas",
                    detail: "Define system prompts, models, and tool behavior per agent."
                )

                HStack(spacing: 12) {
                    Button("Open Agents", action: onOpenAgents)
                        .buttonStyle(OnboardingSecondaryButtonStyle())

                    Button("Skip for now", action: onSkip)
                        .buttonStyle(OnboardingGhostButtonStyle())
                }
            }
        }
    }
}

// MARK: - Done

struct OnboardingDoneStep: View {
    var body: some View {
        OnboardingStepContainer(
            eyebrow: "All set",
            title: "You're ready to chat",
            subtitle: "We'll open a new session in your default project folder. Pick an agent and model from the chat header anytime."
        ) {
            VStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 48, weight: .medium))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [AppColors.accent, AppColors.accent.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .padding(.vertical, 12)

                Text("Setup complete — welcome to Grok Agent Manager.")
                    .font(AppTypography.callout())
                    .foregroundStyle(AppColors.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Shared Components

struct OnboardingStepContainer<Content: View>: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(eyebrow.uppercased())
                    .font(AppTypography.caption())
                    .fontWeight(.semibold)
                    .foregroundStyle(AppColors.accent)
                    .tracking(1.2)

                Text(title)
                    .font(AppTypography.title())
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(AppTypography.callout())
                    .foregroundStyle(AppColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
        }
        .frame(maxWidth: 520, alignment: .leading)
    }
}

struct OnboardingFeatureRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColors.accent)
                .frame(width: 32, height: 32)
                .background(AppColors.accent.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(AppTypography.callout())
                    .fontWeight(.semibold)
                Text(detail)
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
    }
}

struct OnboardingAuthStatusCard: View {
    let state: AuthState

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: statusIcon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(statusColor)
                .frame(width: 44, height: 44)
                .background(statusColor.opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text("Authentication")
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
                Text(statusTitle)
                    .font(AppTypography.headline())
                Text(statusDetail)
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }

    private var statusIcon: String {
        switch state {
        case .authenticated: return "checkmark.circle.fill"
        case .notAuthenticated: return "person.crop.circle.badge.xmark"
        case .checking: return "arrow.triangle.2.circlepath"
        case .error: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private var statusColor: Color {
        switch state {
        case .authenticated: return .green
        case .notAuthenticated: return .orange
        case .checking: return AppColors.accent
        case .error: return .red
        case .unknown: return AppColors.secondaryText
        }
    }

    private var statusTitle: String {
        switch state {
        case .authenticated: return "Signed in"
        case .notAuthenticated: return "Not signed in"
        case .checking: return "Checking…"
        case .error: return "Error"
        case .unknown: return "Unknown"
        }
    }

    private var statusDetail: String {
        switch state {
        case .authenticated(let version):
            return version
        case .notAuthenticated:
            return "Run grok login to connect your Grok subscription."
        case .checking:
            return "Verifying credentials with grok models…"
        case .error(let message):
            return message
        case .unknown:
            return "Status will update after the first check."
        }
    }
}

struct OnboardingInlineNotice: View {
    let icon: String
    let tint: Color
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(message)
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Button Styles

struct OnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(AppColors.accent.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct OnboardingSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(AppColors.codeBackground.opacity(configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }
    }
}

struct OnboardingGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTypography.callout())
            .foregroundStyle(AppColors.secondaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
import SwiftUI

struct OnboardingView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AgentStore.self) private var agentStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator
    @Environment(\.grokAuthService) private var authService

    private var sessionCoordinator: SessionCoordinator {
        runtimeCoordinator.sessionDependencies.sessionCoordinator
    }

    @State private var viewModel: OnboardingViewModel?

    var body: some View {
        ZStack {
            AppColors.background
                .ignoresSafeArea()

            // Ambient accent glow
            RadialGradient(
                colors: [AppColors.accent.opacity(0.18), .clear],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 420
            )
            .ignoresSafeArea()

            if let viewModel {
                VStack(spacing: 0) {
                    onboardingHeader(viewModel: viewModel)

                    Divider()
                        .overlay(AppColors.separator)

                    ScrollView {
                        stepContent(viewModel: viewModel)
                            .padding(.horizontal, 48)
                            .padding(.vertical, 36)
                            .frame(maxWidth: .infinity)
                    }

                    Divider()
                        .overlay(AppColors.separator)

                    onboardingFooter(viewModel: viewModel)
                }
            } else {
                ProgressView("Loading setup…")
                    .font(AppTypography.callout())
            }
        }
        .frame(minWidth: 640, minHeight: 520)
        .task {
            guard viewModel == nil else { return }

            let model = OnboardingViewModel(
                settingsStore: settingsStore,
                authService: authService,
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
                },
                onAuthStateChanged: { state in
                    runtimeCoordinator.mirrorAuthState(state, appState: appState)
                },
                onComplete: {
                    appState.showOnboarding = false
                    appState.selectedSidebarItem = .sessions
                    Task { await startFirstSession() }
                }
            )
            viewModel = model
            await model.bootstrap(
                launchResolvedPath: appState.resolvedGrokPath,
                launchVersion: appState.grokVersion
            )
        }
        .onChange(of: appState.authState) { _, newState in
            viewModel?.updateAuthState(newState)
        }
    }

    // MARK: - Header

    private func onboardingHeader(viewModel: OnboardingViewModel) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppColors.accent)

                Text("Guided Setup")
                    .font(AppTypography.headline())

                Spacer()

                Text("\(viewModel.currentStep.rawValue + 1) of \(viewModel.steps.count)")
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }

            HStack(spacing: 6) {
                ForEach(viewModel.steps) { step in
                    OnboardingProgressSegment(
                        step: step,
                        current: viewModel.currentStep,
                        isComplete: step.rawValue < viewModel.currentStep.rawValue
                    )
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 20)
    }

    // MARK: - Step Content

    @ViewBuilder
    private func stepContent(viewModel: OnboardingViewModel) -> some View {
        switch viewModel.currentStep {
        case .welcome:
            OnboardingWelcomeStep()
        case .findGrok:
            OnboardingFindGrokStep(viewModel: viewModel)
        case .signIn:
            OnboardingSignInStep(viewModel: viewModel)
        case .defaultFolder:
            OnboardingDefaultFolderStep(viewModel: viewModel)
        case .optionalAgent:
            OnboardingOptionalAgentStep(
                onOpenAgents: {
                    appState.selectedSidebarItem = .agents
                },
                onSkip: {
                    viewModel.skipCurrentStep()
                }
            )
        case .done:
            OnboardingDoneStep()
        }
    }

    // MARK: - Footer

    private func onboardingFooter(viewModel: OnboardingViewModel) -> some View {
        HStack {
            if viewModel.currentStep != .welcome {
                Button("Back") {
                    viewModel.goBack()
                }
                .buttonStyle(OnboardingGhostButtonStyle())
            }

            Spacer()

            if viewModel.currentStep == .optionalAgent {
                Button("Skip") {
                    viewModel.skipCurrentStep()
                }
                .buttonStyle(OnboardingGhostButtonStyle())
            }

            Button(primaryActionTitle(for: viewModel.currentStep)) {
                viewModel.goForward()
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
            .disabled(!canAdvance(viewModel: viewModel))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 18)
    }

    private func primaryActionTitle(for step: OnboardingStep) -> String {
        switch step {
        case .welcome: return "Get Started"
        case .findGrok: return "Continue"
        case .signIn: return viewModel?.isAuthenticated == true ? "Continue" : "Sign In Required"
        case .defaultFolder: return "Continue"
        case .optionalAgent: return "Continue"
        case .done: return "Start Chatting"
        }
    }

    private func canAdvance(viewModel: OnboardingViewModel) -> Bool {
        switch viewModel.currentStep {
        case .welcome:
            return true
        case .findGrok:
            return viewModel.canAdvanceFromFindGrok
        case .signIn:
            return viewModel.canAdvanceFromSignIn
        case .defaultFolder:
            return !viewModel.defaultCwdText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .optionalAgent, .done:
            return true
        }
    }

    // MARK: - Actions

    private func startFirstSession() async {
        guard appState.grokFound else { return }

        let defaultCwdPath = settingsStore.settings.defaultCwd
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: defaultCwdPath, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return
        }

        let cwdURL = URL(fileURLWithPath: defaultCwdPath, isDirectory: true)
        do {
            try await sessionCoordinator.createNewSession(
                cwd: cwdURL,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
            appState.selectedSessionID = sessionCoordinator.activeSession?.id
        } catch {
            // Session creation errors surface in chat on next interaction.
        }
    }
}

// MARK: - Progress Segment

private struct OnboardingProgressSegment: View {
    let step: OnboardingStep
    let current: OnboardingStep
    let isComplete: Bool

    private var isActive: Bool { step == current }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isComplete ? "checkmark.circle.fill" : step.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(segmentColor)
                .frame(width: 22, height: 22)
                .background(segmentColor.opacity(isActive || isComplete ? 0.15 : 0.06))
                .clipShape(Circle())

            if isActive {
                Text(step.title)
                    .font(AppTypography.caption())
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
    }

    private var segmentColor: Color {
        if isComplete || isActive {
            return AppColors.accent
        }
        return AppColors.secondaryText.opacity(0.5)
    }
}

// MARK: - Environment

enum GrokAuthServiceEnvironment {
    struct Key: EnvironmentKey {
        static let defaultValue = GrokAuthService(grokURL: nil)
    }
}

extension EnvironmentValues {
    var grokAuthService: GrokAuthService {
        get { self[GrokAuthServiceEnvironment.Key.self] }
        set { self[GrokAuthServiceEnvironment.Key.self] = newValue }
    }
}
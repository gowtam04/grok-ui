import SwiftUI

struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Environment(ChatViewModel.self) private var chatViewModel
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(SettingsStore.self) private var settingsStore

    @State private var thoughtExpanded = true

    var body: some View {
        @Bindable var chatViewModel = chatViewModel

        VStack(spacing: 0) {
            bannerSection

            header

            Divider()
                .overlay(AppColors.separator)

            MessageListView(
                messages: chatViewModel.messages,
                isStreaming: chatViewModel.isStreaming
            )

            if showsThoughtSection {
                thoughtSection
            }

            Divider()
                .overlay(AppColors.separator)

            ChatInputView(
                text: $chatViewModel.inputText,
                canSend: chatViewModel.canSend,
                isInputDisabled: chatViewModel.isStreaming,
                onSend: {
                    Task { await sendMessage() }
                }
            )
        }
        .background(AppColors.background)
    }

    // MARK: - Banners

    @ViewBuilder
    private var bannerSection: some View {
        if !appState.grokFound {
            StatusBanner.grokNotFound {
                appState.selectedSidebarItem = .settings
            }
        } else if case .error(let message) = chatViewModel.banner {
            StatusBanner.error(message)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            FolderPickerField(path: chatViewModel.cwd) { url in
                Task { await handleFolderSelected(url) }
            }
            .disabled(!appState.grokFound || !chatViewModel.messages.isEmpty)

            Spacer()

            Label(settingsStore.settings.defaultModel, systemImage: "cpu")
                .font(AppTypography.mono(12))
                .foregroundStyle(AppColors.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(AppColors.cardBackground)
                .clipShape(Capsule())
                .overlay {
                    Capsule()
                        .stroke(AppColors.separator, lineWidth: 1)
                }
                .help("Model: \(settingsStore.settings.defaultModel)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Thoughts

    private var showsThoughtSection: Bool {
        chatViewModel.isStreaming || !sessionCoordinator.liveThought.isEmpty
    }

    private var thoughtSection: some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(AppColors.separator)

            DisclosureGroup(isExpanded: $thoughtExpanded) {
                Group {
                    if sessionCoordinator.liveThought.isEmpty {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
                            Text("Thinking…")
                                .font(AppTypography.mono(12))
                                .foregroundStyle(AppColors.secondaryText)
                        }
                    } else {
                        Text(sessionCoordinator.liveThought)
                            .font(AppTypography.mono(12))
                            .foregroundStyle(AppColors.secondaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 8)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppColors.accent.opacity(0.85))

                    Text(thoughtSectionTitle(for: sessionCoordinator))
                        .font(AppTypography.caption())
                        .fontWeight(.medium)
                        .foregroundStyle(AppColors.secondaryText)

                    if chatViewModel.isStreaming, sessionCoordinator.liveThought.isEmpty {
                        ThinkingShimmer()
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(AppColors.codeBackground.opacity(0.5))
        }
    }

    private func thoughtSectionTitle(for coordinator: SessionCoordinator) -> String {
        if coordinator.liveThought.isEmpty, chatViewModel.isStreaming {
            return "Thinking"
        }
        return "Thoughts"
    }

    // MARK: - Actions

    private func handleFolderSelected(_ url: URL) async {
        guard appState.grokFound else { return }

        do {
            try await sessionCoordinator.createNewSession(
                cwd: url,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
            appState.selectedSessionID = sessionCoordinator.activeSession?.id
        } catch {
            chatViewModel.showError(from: error)
        }
    }

    private func sendMessage() async {
        guard chatViewModel.canSend else { return }

        let text = chatViewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        do {
            try await sessionCoordinator.sendMessage(text)
        } catch {
            chatViewModel.showError(from: error)
            chatViewModel.abortPendingSend(restoreText: text)
        }
    }
}

// MARK: - Thinking Shimmer

private struct ThinkingShimmer: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        Capsule()
            .fill(
                LinearGradient(
                    colors: [
                        AppColors.secondaryText.opacity(0.15),
                        AppColors.secondaryText.opacity(0.45),
                        AppColors.secondaryText.opacity(0.15),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 48, height: 4)
            .mask {
                Capsule()
                    .offset(x: phase)
            }
            .onAppear {
                withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                    phase = 24
                }
            }
    }
}
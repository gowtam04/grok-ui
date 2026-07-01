import SwiftUI

struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Environment(ChatViewModel.self) private var chatViewModel
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(SettingsStore.self) private var settingsStore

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
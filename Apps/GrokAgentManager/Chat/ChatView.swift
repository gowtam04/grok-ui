import SwiftUI

/// Main chat canvas: transcript + floating composer + context bar.
struct ChatView: View {
    @Environment(AppModel.self) private var appModel
    @Bindable var model: ChatSessionModel

    var body: some View {
        ZStack {
            canvasBackground

            VStack(spacing: 0) {
                TranscriptView(
                    messages: model.messages,
                    thinkingText: model.thinkingText,
                    showThinking: model.showThinking,
                    projectName: model.projectDisplayName
                )

                bottomChrome
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            // Keep agent dropdown inventory warm.
            if model.availableAgents.isEmpty {
                await appModel.agents.refresh(projectCwd: model.cwd)
                model.availableAgents = appModel.agents.agents
            }
        }
    }

    // MARK: - Chrome

    private var bottomChrome: some View {
        VStack(spacing: 10) {
            // Soft fade so scrolling content slips under the composer.
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor).opacity(0),
                    Color(nsColor: .windowBackgroundColor).opacity(0.92),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 28)
            .allowsHitTesting(false)

            ComposerView(
                draft: $model.draft,
                canSend: appModel.canSendChat,
                isStreaming: model.isStreaming,
                statusMessage: composerStatusMessage,
                statusIsWarning: true,
                onSend: {
                    Task { await appModel.sendChatIfAllowed() }
                },
                onStop: {
                    Task { await model.stopStreaming() }
                }
            )

            ContextBarView(
                cwd: model.cwd,
                projectName: model.projectDisplayName,
                isLocked: model.isContextLocked,
                cwdInvalid: model.cwd != nil && !model.isCwdValid,
                transportKind: model.transportKind,
                agentName: model.agentName,
                availableAgents: model.availableAgents,
                showResumeBadge: model.showResumeBadge,
                onPickFolder: { model.pickProjectFolder() },
                onSelectAgent: { model.selectAgent($0) }
            )
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 20)
    }

    private var canvasBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            RoundedRectangle(cornerRadius: 0)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.primary.opacity(0.02),
                            Color.primary.opacity(0.0),
                            Color.primary.opacity(0.03),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    /// Soft inline notices for cwd / auth before send.
    private var composerStatusMessage: String? {
        if appModel.isChatBlockedByAuth {
            return "Sign in to Grok to send messages."
        }
        return model.cwdWarning
    }
}

#Preview {
    ChatView(model: ChatSessionModel(services: AppServices()))
        .environment(AppModel())
        .frame(width: 800, height: 600)
        .preferredColorScheme(.dark)
}

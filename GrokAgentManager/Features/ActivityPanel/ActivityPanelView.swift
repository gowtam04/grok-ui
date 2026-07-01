import SwiftUI

struct ActivityPanelView: View {
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(ChatViewModel.self) private var chatViewModel

    var body: some View {
        VStack(spacing: 0) {
            panelHeader

            Divider()
                .overlay(AppColors.separator)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ToolCallLogView(
                        events: sessionCoordinator.liveToolEvents,
                        isStreaming: chatViewModel.isStreaming
                    )

                    ThinkingStreamView(
                        thought: sessionCoordinator.liveThought,
                        isStreaming: chatViewModel.isStreaming
                    )

                    if !sessionCoordinator.livePlan.isEmpty {
                        PlanChecklistView(entries: sessionCoordinator.livePlan)
                    }
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppColors.cardBackground)
    }

    private var panelHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text("Activity")
                    .font(AppTypography.headline())
                    .foregroundStyle(.primary)

                Text(headerSubtitle)
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }

            Spacer()

            if chatViewModel.isStreaming {
                ActivityPulseIndicator()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var headerSubtitle: String {
        if chatViewModel.isStreaming {
            return "Live agent activity"
        }
        if sessionCoordinator.activeSession == nil {
            return "Select a session to inspect tools and plans"
        }
        return "Session activity snapshot"
    }
}

// MARK: - Pulse Indicator

private struct ActivityPulseIndicator: View {
    @State private var isPulsing = false

    var body: some View {
        Circle()
            .fill(AppColors.accent)
            .frame(width: 8, height: 8)
            .scaleEffect(isPulsing ? 1.35 : 0.85)
            .opacity(isPulsing ? 0.55 : 1)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: isPulsing)
            .onAppear { isPulsing = true }
            .help("Agent is working")
    }
}
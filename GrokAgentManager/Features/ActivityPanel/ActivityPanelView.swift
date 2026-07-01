import SwiftUI

struct ActivityPanelView: View {
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator

    private var sessionCoordinator: SessionCoordinator {
        runtimeCoordinator.sessionDependencies.sessionCoordinator
    }

    private var chatViewModel: ChatViewModel {
        runtimeCoordinator.sessionDependencies.chatViewModel
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                QuickActionsSection(cwd: sessionCoordinator.cwd)

                if showActivitySections {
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
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppColors.railBackground)
    }

    private var showActivitySections: Bool {
        chatViewModel.isStreaming
            || !sessionCoordinator.liveToolEvents.isEmpty
            || !sessionCoordinator.liveThought.isEmpty
            || !sessionCoordinator.livePlan.isEmpty
    }
}
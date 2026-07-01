import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator

    @State private var isSidebarHovered = false

    var body: some View {
        @Bindable var appState = appState

        VStack(spacing: 0) {
            SidebarGlobalNav(
                onNewChat: {
                    Task { await createNewSession() }
                },
                isNewChatDisabled: !appState.grokFound,
                searchQuery: $appState.sidebarSearchQuery,
                isSearchExpanded: $appState.isSidebarSearchExpanded
            )

            Divider()
                .overlay(AppColors.separator)
                .padding(.vertical, 4)

            List {
                SessionListView()
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .environment(\.sidebarIsHovered, isSidebarHovered)

            Spacer(minLength: 0)

            Divider()
                .overlay(AppColors.separator)

            VStack(spacing: 2) {
                sidebarNavRow(for: .agents)
                sidebarNavRow(for: .settings)
            }
            .padding(.vertical, 8)
        }
        .background(AppColors.railBackground)
        .onHover { isSidebarHovered = $0 }
    }

    @ViewBuilder
    private func sidebarNavRow(for item: SidebarItem) -> some View {
        let isSelected = appState.selectedSidebarItem == item

        Button {
            appState.selectedSidebarItem = item
        } label: {
            Label(item.title, systemImage: item.symbolName)
                .font(AppTypography.callout())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? AppColors.sidebarSelection.opacity(0.5) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.primary : AppColors.secondaryText)
        .padding(.horizontal, 8)
    }

    private func createNewSession() async {
        await runtimeCoordinator.createNewSession(
            settingsStore: settingsStore,
            appState: appState
        )
    }

}

private extension SidebarItem {
    var title: String {
        switch self {
        case .sessions:
            return "Sessions"
        case .agents:
            return "Agents"
        case .settings:
            return "Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .sessions:
            return "bubble.left.and.bubble.right"
        case .agents:
            return "person.2"
        case .settings:
            return "gearshape"
        }
    }
}
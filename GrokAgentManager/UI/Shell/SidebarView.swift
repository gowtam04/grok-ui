import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(SessionCoordinator.self) private var sessionCoordinator
    @Environment(ChatViewModel.self) private var chatViewModel

    var body: some View {
        @Bindable var appState = appState

        VStack(spacing: 0) {
            List {
                Section {
                    SessionListView()
                } header: {
                    Text("Sessions")
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Divider()
                .overlay(AppColors.separator)

            VStack(spacing: 2) {
                sidebarNavRow(for: .agents)
                sidebarNavRow(for: .settings)
            }
            .padding(.vertical, 6)

            Divider()
                .overlay(AppColors.separator)

            Button {
                Task { await createNewSession() }
            } label: {
                Label("New Session", systemImage: "plus")
                    .font(AppTypography.callout())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(AppColors.accent)
            .disabled(!appState.grokFound)
        }
        .background(AppColors.sidebarBackground)
        .navigationTitle("Grok Agent Manager")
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
                        .fill(isSelected ? AppColors.sidebarSelection : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.primary : AppColors.secondaryText)
        .padding(.horizontal, 8)
    }

    private func createNewSession() async {
        guard appState.grokFound else { return }

        let cwdPath = settingsStore.settings.defaultCwd
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cwdPath, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            chatViewModel.showError(
                from: SessionCoordinatorError.invalidDefaultWorkingDirectory(path: cwdPath)
            )
            return
        }

        let cwdURL = URL(fileURLWithPath: cwdPath, isDirectory: true)

        do {
            try await sessionCoordinator.createNewSession(
                cwd: cwdURL,
                agent: nil,
                model: settingsStore.settings.defaultModel
            )
            appState.selectedSidebarItem = .sessions
            appState.selectedSessionID = sessionCoordinator.activeSession?.id
        } catch {
            chatViewModel.showError(from: error)
        }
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
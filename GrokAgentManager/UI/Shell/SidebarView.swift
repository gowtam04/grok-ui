import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState

        VStack(spacing: 0) {
            List {
                Section {
                    Text("No sessions yet")
                        .font(AppTypography.callout())
                        .foregroundStyle(AppColors.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                        .listRowBackground(
                            appState.selectedSidebarItem == .sessions
                                ? AppColors.sidebarSelection
                                : Color.clear
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.selectedSidebarItem = .sessions
                        }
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
                // Phase 4: create new session via SessionCoordinator
            } label: {
                Label("New Session", systemImage: "plus")
                    .font(AppTypography.callout())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(AppColors.accent)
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
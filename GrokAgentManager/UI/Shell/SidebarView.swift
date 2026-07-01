import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState

        VStack(spacing: 0) {
            List(selection: $appState.selectedSidebarItem) {
                Section {
                    ForEach(SidebarItem.allCases, id: \.self) { item in
                        Label(item.title, systemImage: item.symbolName)
                            .tag(item)
                    }
                } header: {
                    Text("Navigate")
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText)
                }

                Section {
                    Text("No sessions yet")
                        .font(AppTypography.callout())
                        .foregroundStyle(AppColors.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowBackground(Color.clear)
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

            Button {
                // Phase 4: create new session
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
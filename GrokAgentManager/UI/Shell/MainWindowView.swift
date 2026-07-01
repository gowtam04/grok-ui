import SwiftUI

struct MainWindowView: View {
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var isActivityPanelVisible = true

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
        } content: {
            ContentRouterView()
                .navigationSplitViewColumnWidth(min: 400, ideal: 600)
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        activityPanelToggle
                    }
                }
        } detail: {
            if isActivityPanelVisible {
                ActivityPanelView()
                    .navigationSplitViewColumnWidth(min: 280, ideal: 300, max: 340)
            } else {
                Color.clear
                    .frame(width: 0)
            }
        }
        .background(AppColors.background)
        .onChange(of: isActivityPanelVisible) { _, isVisible in
            columnVisibility = isVisible ? .all : .doubleColumn
        }
        .onChange(of: columnVisibility) { _, visibility in
            switch visibility {
            case .detailOnly:
                isActivityPanelVisible = true
            case .doubleColumn:
                isActivityPanelVisible = false
            default:
                isActivityPanelVisible = true
            }
        }
    }

    private var activityPanelToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                isActivityPanelVisible.toggle()
                columnVisibility = isActivityPanelVisible ? .all : .doubleColumn
            }
        } label: {
            Label(
                isActivityPanelVisible ? "Hide Activity Panel" : "Show Activity Panel",
                systemImage: isActivityPanelVisible ? "sidebar.right" : "sidebar.right.fill"
            )
        }
        .help(isActivityPanelVisible ? "Hide activity panel" : "Show activity panel")
    }
}
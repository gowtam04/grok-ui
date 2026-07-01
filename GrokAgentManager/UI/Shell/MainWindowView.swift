import SwiftUI

struct MainWindowView: View {
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
        } content: {
            ContentRouterView()
                .navigationSplitViewColumnWidth(min: 400, ideal: 600)
        } detail: {
            ActivityPanelPlaceholderView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 300, max: 340)
        }
        .background(AppColors.background)
    }
}
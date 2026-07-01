import SwiftUI

struct MainWindowView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(AppRuntimeCoordinator.self) private var runtimeCoordinator
    @Environment(\.grokAuthService) private var authService
    @Environment(\.scenePhase) private var scenePhase

    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var isActivityPanelVisible = true

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(
                    min: AppMetrics.sidebarMinWidth,
                    ideal: AppMetrics.sidebarIdealWidth,
                    max: AppMetrics.sidebarMaxWidth
                )
        } content: {
            ContentRouterView()
                .navigationSplitViewColumnWidth(min: 400, ideal: 600)
                .overlay {
                    RoundedRectangle(cornerRadius: 0)
                        .stroke(AppColors.focusBorder, lineWidth: AppMetrics.focusBorderWidth)
                        .allowsHitTesting(false)
                }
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
        .overlay {
            if appState.showOnboarding {
                ZStack {
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()

                    OnboardingView()
                        .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: appState.showOnboarding)
        .background {
            Button("") {
                Task {
                    await runtimeCoordinator.createNewSession(
                        settingsStore: settingsStore,
                        appState: appState
                    )
                }
            }
            .keyboardShortcut("n", modifiers: .command)
            .hidden()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                await runtimeCoordinator.refreshAuthOnForegroundIfNeeded(
                    authService: authService,
                    appState: appState
                )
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
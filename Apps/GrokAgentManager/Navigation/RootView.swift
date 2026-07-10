import SwiftUI

/// Three-pane shell: sidebar · main content · activity panel.
struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showActivityPanel = true

    var body: some View {
        @Bindable var appModel = appModel

        Group {
            if appModel.showSetupWizard {
                SetupWizardView(model: appModel.setupWizard) {
                    appModel.finishSetup()
                }
            } else {
                mainShell
            }
        }
        .task {
            if !appModel.showSetupWizard {
                await appModel.bootstrap()
            }
        }
    }

    private var mainShell: some View {
        @Bindable var appModel = appModel

        return NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(selection: $appModel.destination)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
        } detail: {
            detailChrome
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 960, minHeight: 560)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    Label("Grok Agent Manager", systemImage: "sparkles")
                        .labelStyle(.titleAndIcon)
                        .font(.headline)
                    if appModel.destination == .sessions {
                        Text(appModel.chat.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if appModel.chat.isStreaming {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Streaming")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if appModel.destination == .sessions {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showActivityPanel.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.trailing")
                            .symbolVariant(showActivityPanel ? .fill : .none)
                    }
                    .help(showActivityPanel ? "Hide activity panel" : "Show activity panel")
                    .accessibilityLabel(showActivityPanel ? "Hide activity panel" : "Show activity panel")
                }
            }
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailChrome: some View {
        ZStack(alignment: .top) {
            mainSplit
            overlays
        }
    }

    private var mainSplit: some View {
        HStack(spacing: 0) {
            mainContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showActivityPanel, appModel.destination == .sessions {
                Divider()
                ActivityPanelView(model: appModel.chat.activity)
                    .frame(minWidth: 280, idealWidth: 310, maxWidth: 360)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showActivityPanel)
    }

    @ViewBuilder
    private var mainContent: some View {
        switch appModel.destination {
        case .sessions:
            ChatView(model: appModel.chat)
        case .agents:
            AgentsGridView(model: appModel.agents)
        case .settings:
            SettingsView(model: appModel.settingsModel)
        }
    }

    private var overlays: some View {
        VStack(spacing: 8) {
            if let banner = appModel.banner {
                BannerView(
                    message: banner,
                    style: bannerStyle(for: banner),
                    actionTitle: appModel.bannerActionTitle,
                    onAction: appModel.bannerActionTitle == nil
                        ? nil
                        : { appModel.handleBannerAction() },
                    onDismiss: {
                        if appModel.chat.needsRestart {
                            // Dismissing does not clear recovery state; Restart stays available on next failure UI.
                        }
                        appModel.dismissBanner()
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let toast = appModel.toast {
                ToastOverlay(error: toast) {
                    appModel.dismissToast()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 20)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appModel.banner)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appModel.toast?.id)
    }

    private func bannerStyle(for message: String) -> BannerView.Style {
        if appModel.chat.needsRestart
            || message.localizedCaseInsensitiveContains("process stopped")
            || message.localizedCaseInsensitiveContains("process failed")
        {
            return .error
        }
        if message.localizedCaseInsensitiveContains("restarted") {
            return .success
        }
        if message.localizedCaseInsensitiveContains("sign in") {
            return .warning
        }
        if message.localizedCaseInsensitiveContains("history restored") {
            return .info
        }
        if message.localizedCaseInsensitiveContains("not found") {
            return .error
        }
        if message.localizedCaseInsensitiveContains("folder") {
            return .warning
        }
        return .warning
    }
}

#Preview {
    RootView()
        .environment(AppModel())
        .frame(width: 1100, height: 720)
        .preferredColorScheme(.dark)
}

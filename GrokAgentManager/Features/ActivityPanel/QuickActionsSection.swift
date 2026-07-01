import AppKit
import SwiftUI

struct QuickActionsSection: View {
    let cwd: URL?

    var body: some View {
        VStack(spacing: 8) {
            QuickActionCard(
                icon: "folder",
                title: "Files",
                subtitle: "Browse project files",
                badge: "XP",
                isDisabled: cwd == nil,
                action: revealInFinder
            )

            QuickActionCard(
                icon: "globe",
                title: "Browser",
                subtitle: "Open a website",
                badge: "XP",
                isDisabled: true,
                action: {}
            )

            QuickActionCard(
                icon: "doc.text.magnifyingglass",
                title: "Review",
                subtitle: "View code changes",
                badge: "v0.6",
                isDisabled: true,
                action: {}
            )

            QuickActionCard(
                icon: "terminal",
                title: "Terminal",
                subtitle: "Start an interactive shell",
                isDisabled: true,
                action: {}
            )
        }
    }

    private func revealInFinder() {
        guard let cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([cwd])
    }
}
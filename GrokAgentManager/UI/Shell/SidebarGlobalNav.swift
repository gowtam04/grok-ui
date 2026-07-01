import SwiftUI

struct SidebarGlobalNav: View {
    let onNewChat: () -> Void
    let isNewChatDisabled: Bool
    @Binding var searchQuery: String
    @Binding var isSearchExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            navButton(
                title: "New Chat",
                symbol: "square.and.pencil",
                isDisabled: isNewChatDisabled,
                help: "Start a new session",
                action: onNewChat
            )

            if isSearchExpanded {
                SidebarSearchBar(query: $searchQuery)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            } else {
                navButton(
                    title: "Search",
                    symbol: "magnifyingglass",
                    help: "Search sessions",
                    action: { isSearchExpanded = true }
                )
            }

            navButton(
                title: "Plugins",
                symbol: "puzzlepiece.extension",
                isDisabled: true,
                help: "Coming soon"
            )

            navButton(
                title: "Automations",
                symbol: "bolt.horizontal.circle",
                isDisabled: true,
                help: "Coming soon"
            )
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func navButton(
        title: String,
        symbol: String,
        isDisabled: Bool = false,
        help: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        Button {
            action?()
        } label: {
            Label(title, systemImage: symbol)
                .font(AppTypography.callout())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(isDisabled ? AppColors.secondaryText.opacity(0.5) : .primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || action == nil)
        .help(help ?? title)
    }
}
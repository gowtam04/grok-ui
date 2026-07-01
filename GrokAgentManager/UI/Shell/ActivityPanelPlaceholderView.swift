import SwiftUI

struct ActivityPanelPlaceholderView: View {
    var body: some View {
        VStack(spacing: 0) {
            PlaceholderBanner(
                phase: "Phase 6",
                detail: "Live tool calls, thinking, and plan UI arrive with ACP integration."
            )

            VStack(alignment: .leading, spacing: 16) {
                panelSection(
                    title: "Activity",
                    symbol: "wrench.and.screwdriver",
                    detail: "Tool calls will stream here during agent turns."
                )

                panelSection(
                    title: "Thinking",
                    symbol: "brain.head.profile",
                    detail: "Reasoning chunks appear while Grok works."
                )

                panelSection(
                    title: "Plan",
                    symbol: "checklist",
                    detail: "Task checklist from plan events."
                )

                Spacer()
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppColors.cardBackground)
    }

    @ViewBuilder
    private func panelSection(title: String, symbol: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(AppTypography.headline())
                .foregroundStyle(.primary)

            Text(detail)
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.codeBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }
}
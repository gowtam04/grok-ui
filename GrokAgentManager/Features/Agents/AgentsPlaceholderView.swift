import SwiftUI

struct AgentsPlaceholderView: View {
    private let placeholderAgents = [
        ("build", "General-purpose coding agent", "built-in"),
        ("review", "Code review and feedback", "built-in"),
        ("debug", "Investigate failures and logs", "built-in"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Agents")
                            .font(AppTypography.largeTitle())
                        Text("Manage Grok agent profiles from ~/.grok/agents/")
                            .font(AppTypography.callout())
                            .foregroundStyle(AppColors.secondaryText)
                    }

                    Spacer()

                    Label("New Agent", systemImage: "plus")
                        .font(AppTypography.callout())
                        .foregroundStyle(AppColors.accent.opacity(0.5))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppColors.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 16)],
                    spacing: 16
                ) {
                    ForEach(placeholderAgents, id: \.0) { agent in
                        agentCard(name: agent.0, description: agent.1, source: agent.2)
                    }
                }
            }
            .padding(24)
        }
        .background(AppColors.background)
    }

    @ViewBuilder
    private func agentCard(name: String, description: String, source: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(name)
                    .font(AppTypography.headline())
                Spacer()
                Text(source)
                    .font(AppTypography.mono(11))
                    .foregroundStyle(AppColors.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppColors.codeBackground)
                    .clipShape(Capsule())
            }

            Text(description)
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)
                .lineLimit(2)

            Spacer(minLength: 0)

            HStack {
                Label("Edit", systemImage: "square.and.pencil")
                Spacer()
                Label("Chat", systemImage: "bubble.left")
            }
            .font(AppTypography.caption())
            .foregroundStyle(AppColors.accent.opacity(0.5))
        }
        .padding(16)
        .frame(minHeight: 140, alignment: .topLeading)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }
}
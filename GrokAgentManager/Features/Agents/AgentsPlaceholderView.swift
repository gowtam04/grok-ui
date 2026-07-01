import SwiftUI

struct AgentsPlaceholderView: View {
    var body: some View {
        VStack(spacing: 0) {
            PlaceholderBanner(
                phase: "Phase 7",
                detail: "Agent CRUD and inspect-driven grid are not wired yet."
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Agents")
                            .font(AppTypography.largeTitle())
                        Text("Manage Grok agent profiles from ~/.grok/agents/")
                            .font(AppTypography.callout())
                            .foregroundStyle(AppColors.secondaryText)
                    }

                    VStack(spacing: 12) {
                        Image(systemName: "person.2")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(AppColors.secondaryText.opacity(0.6))

                        Text("No agents to show")
                            .font(AppTypography.title())

                        Text("Built-in and user agents will appear here after grok inspect integration.")
                            .font(AppTypography.body())
                            .foregroundStyle(AppColors.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                }
                .padding(24)
            }
        }
        .background(AppColors.background)
    }
}
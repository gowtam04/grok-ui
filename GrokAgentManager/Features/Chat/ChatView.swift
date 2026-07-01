import SwiftUI

struct ChatView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            if !appState.grokFound {
                grokNotFoundBanner
            }

            PlaceholderBanner(
                phase: "Phase 3",
                detail: "Headless chat and streaming arrive in the next build phase."
            )

            header

            Divider()
                .overlay(AppColors.separator)

            Spacer()

            emptyState

            Divider()
                .overlay(AppColors.separator)

            inputStub
        }
        .background(AppColors.background)
    }

    private var grokNotFoundBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Grok CLI not found")
                    .font(AppTypography.callout())
                    .fontWeight(.semibold)

                Text("Install from x.ai/cli or set the binary path in Settings.")
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }

            Spacer(minLength: 0)

            Button("Open Settings") {
                appState.selectedSidebarItem = .settings
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColors.accent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.orange.opacity(0.1))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AppColors.separator)
                .frame(height: 1)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Label("No project folder", systemImage: "folder")
                .font(AppTypography.callout())
                .foregroundStyle(AppColors.secondaryText)

            Spacer()

            Label("Default model", systemImage: "cpu")
                .font(AppTypography.mono(12))
                .foregroundStyle(AppColors.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(AppColors.cardBackground)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(AppColors.secondaryText.opacity(0.6))

            Text("Start a session")
                .font(AppTypography.title())
                .foregroundStyle(.primary)

            Text("Pick a project folder and ask Grok to help with your codebase.")
                .font(AppTypography.body())
                .foregroundStyle(AppColors.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding(32)
    }

    private var inputStub: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Text("Ask Grok…")
                .font(AppTypography.body())
                .foregroundStyle(AppColors.secondaryText.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AppColors.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(AppColors.separator, lineWidth: 1)
                }

            Image(systemName: "arrow.up.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(AppColors.accent.opacity(0.4))
        }
        .padding(16)
        .allowsHitTesting(false)
    }
}
import SwiftUI

struct ThinkingStreamView: View {
    let thought: String
    let isStreaming: Bool

    @State private var isExpanded = true

    var body: some View {
        if isStreaming || !thought.isEmpty {
            thinkingCard
        }
    }

    private var thinkingCard: some View {
        ActivitySectionCard(
            title: "Thinking",
            symbol: "brain.head.profile",
            badge: nil
        ) {
            DisclosureGroup(isExpanded: $isExpanded) {
                Group {
                    if thought.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.75)
                            Text("Thinking…")
                                .font(AppTypography.mono(12))
                                .foregroundStyle(AppColors.secondaryText)
                            ThinkingShimmerBar()
                        }
                    } else {
                        Text(thought)
                            .font(AppTypography.mono(12))
                            .foregroundStyle(AppColors.secondaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineSpacing(3)
                    }
                }
                .padding(.top, 8)
            } label: {
                HStack(spacing: 8) {
                    Text(sectionLabel)
                        .font(AppTypography.caption())
                        .fontWeight(.medium)
                        .foregroundStyle(AppColors.secondaryText)

                    if isStreaming, thought.isEmpty {
                        ThinkingShimmerBar()
                    }
                }
            }
        }
        .onChange(of: isStreaming) { _, streaming in
            if streaming {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded = true
                }
            } else if !thought.isEmpty {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isExpanded = false
                }
            }
        }
        .onAppear {
            isExpanded = isStreaming || !thought.isEmpty
        }
    }

    private var sectionLabel: String {
        if thought.isEmpty, isStreaming {
            return "Reasoning in progress"
        }
        return thought.isEmpty ? "No thoughts yet" : "Captured thoughts"
    }
}

// MARK: - Shimmer

private struct ThinkingShimmerBar: View {
    @State private var phase: CGFloat = -18

    var body: some View {
        Capsule()
            .fill(
                LinearGradient(
                    colors: [
                        AppColors.secondaryText.opacity(0.12),
                        AppColors.secondaryText.opacity(0.42),
                        AppColors.secondaryText.opacity(0.12),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 56, height: 4)
            .offset(x: phase)
            .onAppear {
                withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) {
                    phase = 18
                }
            }
    }
}
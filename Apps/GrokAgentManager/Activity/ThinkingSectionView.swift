import SwiftUI

/// Collapsible monospaced thought stream. Auto-expands while active.
struct ThinkingSectionView: View {
    let text: String
    let isActive: Bool
    @Binding var isExpanded: Bool
    var onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    Image(systemName: "brain.head.profile")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isActive ? Color.accentColor.opacity(0.9) : .secondary)
                        .symbolEffect(.pulse, isActive: isActive)

                    Text(isActive && text.isEmpty ? "Thinking…" : "Thinking")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if isActive {
                        ThinkingShimmer()
                    }

                    Spacer(minLength: 4)

                    if !text.isEmpty {
                        Text("\(text.count) chars")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.quaternary)
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.quaternary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Collapse thinking" : "Expand thinking")

            if isExpanded, !text.isEmpty {
                ScrollView {
                    Text(text)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                }
                .frame(maxHeight: 180)
                .transition(.opacity.combined(with: .move(edge: .top)))
            } else if isExpanded, text.isEmpty, isActive {
                Text("Streaming thoughts…")
                    .font(.caption2.italic())
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isActive
                                ? Color.accentColor.opacity(0.22)
                                : Color.primary.opacity(0.06),
                            lineWidth: 0.5
                        )
                }
        }
        .animation(.easeInOut(duration: 0.18), value: isExpanded)
    }
}

// MARK: - Shimmer label

private struct ThinkingShimmer: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        Text("live")
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.accentColor.opacity(0.55),
                                Color.accentColor.opacity(0.9),
                                Color.accentColor.opacity(0.55),
                            ],
                            startPoint: UnitPoint(x: phase - 0.5, y: 0.5),
                            endPoint: UnitPoint(x: phase + 0.5, y: 0.5)
                        )
                    )
            }
            .onAppear {
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    phase = 1.2
                }
            }
            .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 12) {
        ThinkingSectionView(
            text: "I should inspect the auth module first, then propose a refactor plan…",
            isActive: true,
            isExpanded: .constant(true),
            onToggle: {}
        )
        ThinkingSectionView(
            text: "Done thinking about the approach.",
            isActive: false,
            isExpanded: .constant(false),
            onToggle: {}
        )
    }
    .padding()
    .frame(width: 320)
    .preferredColorScheme(.dark)
}

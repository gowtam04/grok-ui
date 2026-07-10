import SwiftUI
import GrokDomain

/// Single transcript row: user (right, accent pill) or assistant (left, prose).
struct MessageBubbleView: View {
    let message: Message

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if message.role == .user {
                Spacer(minLength: 48)
                userBubble
            } else {
                assistantBlock
                Spacer(minLength: 32)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - User

    private var userBubble: some View {
        Text(message.content)
            .font(.body)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.18))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 0.5)
                    }
            }
            .frame(maxWidth: 520, alignment: .trailing)
    }

    // MARK: - Assistant

    private var assistantBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "sparkle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Grok")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.3)
                if message.isStreaming {
                    StreamingCursor()
                }
            }

            assistantBody
                .textSelection(.enabled)
                .frame(maxWidth: 680, alignment: .leading)
        }
    }

    @ViewBuilder
    private var assistantBody: some View {
        let content = message.content
        if content.isEmpty, message.isStreaming {
            Text("Thinking…")
                .font(.body)
                .foregroundStyle(.tertiary)
                .italic()
        } else if let attributed = try? AttributedString(
            markdown: content,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            Text(attributed)
                .font(.body)
                .lineSpacing(3)
                .foregroundStyle(.primary)
        } else {
            Text(content)
                .font(.body)
                .lineSpacing(3)
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Streaming cursor

private struct StreamingCursor: View {
    @State private var on = true

    var body: some View {
        Capsule()
            .fill(Color.accentColor.opacity(0.85))
            .frame(width: 6, height: 6)
            .opacity(on ? 1 : 0.2)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    on = false
                }
            }
            .accessibilityLabel("Streaming")
    }
}

#Preview {
    VStack(spacing: 16) {
        MessageBubbleView(
            message: Message(
                id: UUID(),
                role: .user,
                content: "Refactor the auth module",
                createdAt: .now,
                isStreaming: false
            )
        )
        MessageBubbleView(
            message: Message(
                id: UUID(),
                role: .assistant,
                content: "Sure — I'll inspect `AuthService` and outline a plan.",
                createdAt: .now,
                isStreaming: true
            )
        )
    }
    .padding()
    .frame(width: 640)
    .preferredColorScheme(.dark)
}

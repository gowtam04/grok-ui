import SwiftUI

struct MessageBubbleView: View {
    let message: ChatMessageItem

    var body: some View {
        switch message.role {
        case .user:
            userBubble
        case .assistant:
            assistantBubble
        case .system:
            systemBubble
        }
    }

    // MARK: - User

    private var userBubble: some View {
        HStack(alignment: .top, spacing: 0) {
            Spacer(minLength: 72)

            Text(message.content)
                .font(AppTypography.body())
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AppColors.accent.opacity(0.18))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppColors.accent.opacity(0.25), lineWidth: 1)
                }
        }
    }

    // MARK: - Assistant

    private var assistantBubble: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                if message.content.isEmpty, message.isStreaming {
                    StreamingIndicator()
                } else {
                    MarkdownText(content: message.content)

                    if message.isStreaming {
                        StreamingIndicator()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 48)
        }
    }

    // MARK: - System

    private var systemBubble: some View {
        HStack {
            Spacer()
            Text(message.content)
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
                .italic()
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Streaming Indicator

private struct StreamingIndicator: View {
    @State private var visible = true

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(AppColors.accent)
                .frame(width: 2, height: 14)
                .opacity(visible ? 1 : 0.2)

            Text("Streaming")
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                visible.toggle()
            }
        }
    }
}
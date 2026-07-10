import SwiftUI
import GrokDomain

/// Scrollable message list with bottom-anchored streaming behavior.
struct TranscriptView: View {
    let messages: [Message]
    var thinkingText: String
    var showThinking: Bool
    var projectName: String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if messages.isEmpty {
                        emptyState
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                    } else {
                        ForEach(messages, id: \.id) { message in
                            MessageBubbleView(message: message)
                                .id(message.id)
                        }

                        if showThinking, !thinkingText.isEmpty {
                            thinkingStrip
                                .id("thinking")
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: messages.count) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: messages.last?.content) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: thinkingText) { _, _ in
                if showThinking {
                    scrollToBottom(proxy)
                }
            }
        }
    }

    private var emptyState: some View {
        EmptyStateView(
            systemImage: "text.bubble",
            title: emptyHeadline,
            message: emptyMessage
        )
        .frame(maxHeight: 280)
    }

    private var emptyHeadline: String {
        if projectName == "No folder" {
            return "What should we build?"
        }
        return "What should we build in \(projectName)?"
    }

    private var emptyMessage: String {
        if projectName == "No folder" {
            return "Choose a project folder below, then ask Grok to help."
        }
        return "Ask Grok to explore, refactor, or ship something in this project."
    }

    private var thinkingStrip: some View {
        DisclosureGroup(isExpanded: .constant(true)) {
            Text(thinkingText)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            Label("Thinking", systemImage: "brain.head.profile")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
        .padding(.trailing, 48)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }
}

#Preview {
    TranscriptView(
        messages: [],
        thinkingText: "",
        showThinking: false,
        projectName: "grok-ui"
    )
    .preferredColorScheme(.dark)
}

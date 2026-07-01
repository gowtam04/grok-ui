import SwiftUI

struct MessageListView: View {
    let messages: [ChatMessageItem]
    var isStreaming: Bool = false
    var streamRevision: Int = 0
    var projectName: String?

    private let bottomAnchorID = "message-list-bottom"

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    if messages.isEmpty {
                        emptyState
                            .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)

                            VStack(alignment: .leading, spacing: 20) {
                                ForEach(messages) { message in
                                    MessageBubbleView(message: message)
                                        .id(message.id)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Color.clear
                                .frame(height: 1)
                                .id(bottomAnchorID)
                        }
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 24)
                    }
                }
                .onChange(of: messages.count) { _, _ in
                    scrollToBottom(proxy, animated: true)
                }
                .onChange(of: messages.last?.content) { _, _ in
                    scrollToBottom(proxy, animated: false)
                }
                .onChange(of: streamRevision) { _, _ in
                    scrollToBottom(proxy, animated: false)
                }
                .onChange(of: isStreaming) { _, streaming in
                    if streaming {
                        scrollToBottom(proxy, animated: true)
                    }
                }
                .onAppear {
                    scrollToBottom(proxy, animated: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)

            Text(emptyPrompt)
                .font(AppTypography.displayPrompt())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 32)
    }

    private var emptyPrompt: String {
        if let projectName, !projectName.isEmpty {
            return "What should we build in \(projectName)?"
        }
        return "What should we build?"
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        guard !messages.isEmpty else { return }

        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(bottomAnchorID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        }
    }
}
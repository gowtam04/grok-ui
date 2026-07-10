import SwiftUI

/// Floating elevated input card: multiline draft + send / stop.
struct ComposerView: View {
    @Binding var draft: String
    var canSend: Bool
    var isStreaming: Bool
    /// Optional soft notice (missing cwd, auth, etc.).
    var statusMessage: String?
    var statusIsWarning: Bool = true
    var onSend: () -> Void
    var onStop: (() -> Void)?

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let statusMessage, !statusMessage.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: statusIsWarning
                          ? "exclamationmark.triangle.fill"
                          : "info.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(statusIsWarning ? Color.orange : Color.secondary)
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusIsWarning ? Color.orange : Color.secondary)
                        .lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask Grok…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .lineLimit(1...8)
                    .focused($isFocused)
                    .disabled(isStreaming)
                    .onSubmit(of: .text) {
                        // Return sends; shift-return inserts newline via TextField axis.
                        attemptSend()
                    }
                    .accessibilityLabel("Message")

                if isStreaming {
                    stopButton
                } else {
                    sendButton
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isFocused
                                ? Color.accentColor.opacity(0.45)
                                : Color.primary.opacity(0.08),
                            lineWidth: isFocused ? 1 : 0.5
                        )
                }
                .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        }
        .frame(maxWidth: 640)
    }

    private var sendButton: some View {
        Button(action: attemptSend) {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(canSend ? Color.white : Color.secondary)
                .frame(width: 30, height: 30)
                .background {
                    Circle()
                        .fill(canSend ? Color.accentColor : Color.primary.opacity(0.08))
                }
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .help("Send")
        .accessibilityLabel("Send")
        .keyboardShortcut(.return, modifiers: [])
        .animation(.easeInOut(duration: 0.15), value: canSend)
    }

    private var stopButton: some View {
        Button {
            onStop?()
        } label: {
            Image(systemName: "stop.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 30, height: 30)
                .background {
                    Circle()
                        .fill(Color.red.opacity(0.85))
                }
        }
        .buttonStyle(.plain)
        .help("Stop generation")
        .accessibilityLabel("Stop generation")
        .keyboardShortcut(.escape, modifiers: [])
    }

    private func attemptSend() {
        guard canSend else { return }
        onSend()
    }
}

#Preview {
    VStack {
        Spacer()
        ComposerView(
            draft: .constant(""),
            canSend: false,
            isStreaming: false,
            statusMessage: "Choose a project folder before sending.",
            onSend: {},
            onStop: {}
        )
        .padding()
        ComposerView(
            draft: .constant("Hello"),
            canSend: false,
            isStreaming: true,
            onSend: {},
            onStop: {}
        )
        .padding()
    }
    .frame(width: 700, height: 280)
    .preferredColorScheme(.dark)
}

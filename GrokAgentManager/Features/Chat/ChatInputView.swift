import SwiftUI

struct ChatInputView: View {
    @Binding var text: String
    let canSend: Bool
    var isInputDisabled: Bool = false
    let onSend: () -> Void

    private let placeholder = "Ask Grok…"

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppColors.cardBackground)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(AppColors.separator, lineWidth: 1)
                    }

                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(placeholder)
                        .font(AppTypography.body())
                        .foregroundStyle(AppColors.secondaryText.opacity(0.7))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $text)
                    .font(AppTypography.body())
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44, maxHeight: 160)
                    .disabled(isInputDisabled)
                    .onKeyPress(keys: [.return]) { press in
                        if press.modifiers.contains(.shift) {
                            return .ignored
                        }
                        if canSend {
                            onSend()
                        }
                        return .handled
                    }
            }

            Button(action: onSend) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 28))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(
                        canSend ? AppColors.accent : AppColors.secondaryText.opacity(0.35),
                        canSend ? AppColors.accent.opacity(0.25) : AppColors.secondaryText.opacity(0.15)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .help("Send message (Return)")
        }
        .padding(16)
    }
}
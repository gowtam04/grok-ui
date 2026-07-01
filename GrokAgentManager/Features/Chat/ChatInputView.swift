import SwiftUI

struct ChatInputView: View {
    @Binding var text: String
    @Binding var autoApprove: Bool

    let canSend: Bool
    var isInputDisabled: Bool = false
    let models: [String]
    let selectedModel: String
    let isModelDisabled: Bool
    let onSend: () -> Void
    let onModelSelect: (String) -> Void

    private let placeholder = "Ask Grok…"

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            attachMenu

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    PermissionModePill(autoApprove: $autoApprove)

                    ModelPickerPill(
                        models: models,
                        selectedModel: selectedModel,
                        isDisabled: isModelDisabled,
                        onSelect: onModelSelect
                    )

                    Spacer(minLength: 0)

                    voiceStub
                }

                ZStack(alignment: .topLeading) {
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(placeholder)
                            .font(AppTypography.body())
                            .foregroundStyle(AppColors.secondaryText.opacity(0.7))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $text)
                        .font(AppTypography.body())
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 28, maxHeight: 120)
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
            }

            sendButton
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .elevatedSurfaceStyle(cornerRadius: AppMetrics.cornerRadiusLarge)
    }

    private var attachMenu: some View {
        Menu {
            Button("Attach file") {}
                .disabled(true)
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColors.secondaryText)
                .frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton)
        .disabled(true)
        .help("Attachments coming soon")
    }

    private var voiceStub: some View {
        Button {} label: {
            Image(systemName: "mic")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColors.secondaryText.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(true)
        .help("Voice input coming soon")
    }

    private var sendButton: some View {
        Button(action: onSend) {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(canSend ? Color.white : AppColors.secondaryText.opacity(0.4))
                .frame(width: 28, height: 28)
                .background(canSend ? AppColors.accent : AppColors.separator.opacity(0.4))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .help("Send message (Return)")
    }
}
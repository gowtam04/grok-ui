import SwiftUI

struct ChatComposerView: View {
    @Binding var text: String
    @Binding var autoApprove: Bool

    let canSend: Bool
    let isInputDisabled: Bool
    let models: [String]
    let selectedModel: String
    let isModelDisabled: Bool
    let cwd: URL?
    let agents: [AgentProfile]
    let selectedAgentName: String?
    let isFolderDisabled: Bool
    let isAgentDisabled: Bool
    let gitBranch: String?

    let onSend: () -> Void
    let onModelSelect: (String) -> Void
    let onFolderSelect: (URL) -> Void
    let onAgentSelect: (String?) -> Void

    var body: some View {
        VStack(spacing: 10) {
            ChatInputView(
                text: $text,
                autoApprove: $autoApprove,
                canSend: canSend,
                isInputDisabled: isInputDisabled,
                models: models,
                selectedModel: selectedModel,
                isModelDisabled: isModelDisabled,
                onSend: onSend,
                onModelSelect: onModelSelect
            )

            SessionContextBar(
                cwd: cwd,
                agents: agents,
                selectedAgentName: selectedAgentName,
                isFolderDisabled: isFolderDisabled,
                isAgentDisabled: isAgentDisabled,
                gitBranch: gitBranch,
                onFolderSelect: onFolderSelect,
                onAgentSelect: onAgentSelect
            )
        }
        .frame(maxWidth: AppMetrics.composerMaxWidth)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}
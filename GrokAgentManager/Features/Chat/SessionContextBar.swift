import SwiftUI

struct SessionContextBar: View {
    let cwd: URL?
    let agents: [AgentProfile]
    let selectedAgentName: String?
    let isFolderDisabled: Bool
    let isAgentDisabled: Bool
    let gitBranch: String?
    let onFolderSelect: (URL) -> Void
    let onAgentSelect: (String?) -> Void

    var body: some View {
        HStack(spacing: 10) {
            FolderPickerField(path: cwd, onSelect: onFolderSelect)
                .disabled(isFolderDisabled)

            AgentPicker(
                agents: agents,
                selectedAgentName: selectedAgentName,
                isDisabled: isAgentDisabled,
                onSelect: onAgentSelect
            )

            WorkModePicker()

            GitBranchPicker(branch: gitBranch)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: AppMetrics.contextBarMaxWidth)
    }
}
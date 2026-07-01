import SwiftUI

struct AgentPicker: View {
    let agents: [AgentProfile]
    let selectedAgentName: String?
    let isDisabled: Bool
    let onSelect: (String?) -> Void

    init(
        agents: [AgentProfile] = [],
        selectedAgentName: String? = nil,
        isDisabled: Bool = false,
        onSelect: @escaping (String?) -> Void = { _ in }
    ) {
        self.agents = agents
        self.selectedAgentName = selectedAgentName
        self.isDisabled = isDisabled
        self.onSelect = onSelect
    }

    var body: some View {
        Menu {
            Button("Default Agent") {
                onSelect(nil)
            }
            .disabled(isDisabled)

            if !agents.isEmpty {
                Divider()

                ForEach(agents) { agent in
                    Button(agentMenuTitle(agent)) {
                        onSelect(agent.name)
                    }
                    .disabled(isDisabled)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 13, weight: .medium))

                Text(displayName)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppColors.secondaryText)
            }
            .font(AppTypography.callout())
            .foregroundStyle(isDisabled ? AppColors.secondaryText : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppColors.cardBackground)
            .clipShape(Capsule())
            .overlay {
                Capsule()
                    .stroke(AppColors.separator, lineWidth: 1)
            }
        }
        .menuStyle(.borderlessButton)
        .disabled(isDisabled)
        .help(agentPickerHelp)
    }

    private var displayName: String {
        selectedAgentName ?? "Default Agent"
    }

    private var agentPickerHelp: String {
        if isDisabled {
            return "Agent is locked after the first message."
        }
        return "Select an agent profile for this session."
    }

    private func agentMenuTitle(_ agent: AgentProfile) -> String {
        if let description = agent.description, !description.isEmpty {
            return "\(agent.name) — \(description)"
        }
        return "\(agent.name) (\(agent.source.displayName))"
    }
}
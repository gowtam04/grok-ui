import SwiftUI

/// Phase 5 stub — full agent inventory wiring arrives in Phase 7.
struct AgentPicker: View {
    let selectedAgentName: String?
    let isDisabled: Bool
    let onSelect: (String?) -> Void

    init(
        selectedAgentName: String? = nil,
        isDisabled: Bool = false,
        onSelect: @escaping (String?) -> Void = { _ in }
    ) {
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
        } label: {
            Label(displayName, systemImage: "person.crop.circle")
                .font(AppTypography.body())
                .foregroundStyle(isDisabled ? AppColors.secondaryText : .primary)
        }
        .menuStyle(.borderlessButton)
        .disabled(isDisabled)
        .help("Agent selection — full picker in Phase 7")
    }

    private var displayName: String {
        selectedAgentName ?? "Default Agent"
    }
}
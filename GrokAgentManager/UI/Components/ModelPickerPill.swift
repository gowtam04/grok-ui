import SwiftUI

struct ModelPickerPill: View {
    let models: [String]
    let selectedModel: String
    let isDisabled: Bool
    let onSelect: (String) -> Void

    var body: some View {
        Menu {
            if models.isEmpty {
                Button(selectedModel) {}
                    .disabled(true)
            } else {
                ForEach(models, id: \.self) { model in
                    Button(model) {
                        onSelect(model)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(displayLabel)
                    .font(AppTypography.caption())
                    .fontWeight(.medium)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(AppColors.secondaryText)
            }
            .foregroundStyle(isDisabled ? AppColors.secondaryText : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppColors.codeBackground.opacity(0.8))
            .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .disabled(isDisabled)
        .help(isDisabled ? "Model is locked after the first message" : "Select model")
    }

    private var displayLabel: String {
        let components = selectedModel.split(separator: "-")
        if components.count >= 2 {
            return components.map(String.init).joined(separator: " ")
        }
        return selectedModel
    }
}
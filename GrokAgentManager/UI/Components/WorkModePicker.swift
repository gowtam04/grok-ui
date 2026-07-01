import SwiftUI

struct WorkModePicker: View {
    var body: some View {
        Menu {
            Button("Work locally") {}
                .disabled(true)
        } label: {
            HStack(spacing: 5) {
                Text("Work locally")
                    .font(AppTypography.caption())
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(AppColors.secondaryText)
            }
            .foregroundStyle(AppColors.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(AppColors.cardBackground.opacity(0.5))
            .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .help("Execution mode (coming soon)")
    }
}
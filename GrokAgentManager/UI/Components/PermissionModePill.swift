import SwiftUI

struct PermissionModePill: View {
    @Binding var autoApprove: Bool

    var body: some View {
        Menu {
            Button("Full access") {
                autoApprove = true
            }
            Button("Ask first") {
                autoApprove = false
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(AppColors.modeAccent)
                    .frame(width: 6, height: 6)

                Text(autoApprove ? "Full access" : "Ask first")
                    .font(AppTypography.caption())
                    .fontWeight(.medium)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(AppColors.secondaryText)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppColors.codeBackground.opacity(0.8))
            .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .help(autoApprove ? "Tools run without asking" : "You'll be asked before each tool runs")
    }
}
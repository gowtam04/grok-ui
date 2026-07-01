import SwiftUI

struct GitBranchPicker: View {
    let branch: String?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 10, weight: .medium))
            Text(branch ?? "—")
                .font(AppTypography.caption())
                .lineLimit(1)
        }
        .foregroundStyle(AppColors.secondaryText)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(AppColors.cardBackground.opacity(0.5))
        .clipShape(Capsule())
        .help(branch.map { "Git branch: \($0)" } ?? "No git branch detected")
    }
}
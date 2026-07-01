import SwiftUI

/// Marks non-functional preview UI until the owning implementation phase lands.
struct PlaceholderBanner: View {
    let phase: String
    let detail: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hammer.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColors.accent)

            Text("Placeholder · \(phase)")
                .font(AppTypography.caption())
                .fontWeight(.semibold)
                .foregroundStyle(.primary)

            Text(detail)
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppColors.codeBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AppColors.separator)
                .frame(height: 1)
        }
    }
}
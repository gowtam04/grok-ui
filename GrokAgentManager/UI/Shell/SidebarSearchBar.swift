import SwiftUI

struct SidebarSearchBar: View {
    @Binding var query: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColors.secondaryText)

            TextField("Search sessions", text: $query)
                .textFieldStyle(.plain)
                .font(AppTypography.callout())

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AppColors.secondaryText.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(AppColors.cardBackground.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cornerRadiusSmall, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppMetrics.cornerRadiusSmall, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }
}
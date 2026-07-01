import SwiftUI

struct QuickActionCard: View {
    let icon: String
    let title: String
    let subtitle: String
    var badge: String?
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isDisabled ? AppColors.secondaryText.opacity(0.5) : .primary)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(AppTypography.callout())
                            .fontWeight(.medium)
                            .foregroundStyle(isDisabled ? AppColors.secondaryText.opacity(0.6) : .primary)

                        if let badge {
                            Text(badge)
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(AppColors.secondaryText)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(AppColors.separator.opacity(0.5))
                                .clipShape(Capsule())
                        }
                    }

                    Text(subtitle)
                        .font(AppTypography.caption())
                        .foregroundStyle(AppColors.secondaryText)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.cardBackground.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cornerRadiusMedium, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppMetrics.cornerRadiusMedium, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(isDisabled ? "Coming soon" : subtitle)
    }
}
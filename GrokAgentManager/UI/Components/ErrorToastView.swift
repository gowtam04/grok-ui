import SwiftUI

struct ErrorToastView: View {
    let title: String
    let message: String
    var retryTitle: String?
    var onRetry: (() -> Void)?
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.red)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(AppTypography.callout())
                    .fontWeight(.semibold)

                Text(message)
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if let retryTitle, let onRetry {
                    Button(retryTitle, action: onRetry)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppColors.secondaryText)
            }
        }
        .padding(14)
        .frame(maxWidth: 420)
        .background(AppColors.elevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cornerRadiusMedium, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppMetrics.cornerRadiusMedium, style: .continuous)
                .stroke(Color.red.opacity(0.25), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
    }
}
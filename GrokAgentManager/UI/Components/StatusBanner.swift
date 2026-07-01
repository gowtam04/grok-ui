import SwiftUI

struct StatusBanner: View {
    let icon: String
    let iconColor: Color
    let title: String
    let message: String
    var backgroundColor: Color = Color.orange.opacity(0.1)
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(iconColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppTypography.callout())
                    .fontWeight(.semibold)

                Text(message)
                    .font(AppTypography.caption())
                    .foregroundStyle(AppColors.secondaryText)
            }

            Spacer(minLength: 0)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(AppColors.accent)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(backgroundColor)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AppColors.separator)
                .frame(height: 1)
        }
    }
}

extension StatusBanner {
    static func grokNotFound(openSettings: @escaping () -> Void) -> StatusBanner {
        StatusBanner(
            icon: "exclamationmark.triangle.fill",
            iconColor: .orange,
            title: "Grok CLI not found",
            message: "Install from x.ai/cli or set the binary path in Settings.",
            actionTitle: "Open Settings",
            action: openSettings
        )
    }

    static func error(_ message: String) -> StatusBanner {
        StatusBanner(
            icon: "xmark.octagon.fill",
            iconColor: .red,
            title: "Something went wrong",
            message: message,
            backgroundColor: Color.red.opacity(0.08)
        )
    }
}
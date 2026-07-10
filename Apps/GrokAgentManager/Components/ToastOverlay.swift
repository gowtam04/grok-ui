import SwiftUI

/// Dismissible error / notice toast card.
struct ToastOverlay: View {
    let error: UserFacingError
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red.opacity(0.9))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(error.title)
                    .font(.callout.weight(.semibold))
                Text(error.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let recovery = error.recoverySuggestion {
                    Text(recovery)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.3), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        }
        .frame(maxWidth: 480)
    }
}

#Preview {
    ToastOverlay(
        error: UserFacingError(
            title: "Agent error",
            message: "Process exited unexpectedly.",
            recoverySuggestion: "Try sending again or restart the session."
        ),
        onDismiss: {}
    )
    .padding()
    .preferredColorScheme(.dark)
}

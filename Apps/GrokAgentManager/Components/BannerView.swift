import SwiftUI

/// Top-of-window status strip for auth / runtime notices.
struct BannerView: View {
    enum Style {
        case info
        case warning
        case error
        case success

        var tint: Color {
            switch self {
            case .info: return .blue
            case .warning: return .orange
            case .error: return .red
            case .success: return .green
            }
        }

        var icon: String {
            switch self {
            case .info: return "info.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.octagon.fill"
            case .success: return "checkmark.seal.fill"
            }
        }
    }

    var message: String
    var style: Style = .warning
    var actionTitle: String?
    var onAction: (() -> Void)?
    var onDismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: style.icon)
                .foregroundStyle(style.tint)
                .imageScale(.medium)

            Text(message)
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if let actionTitle, let onAction {
                Button(actionTitle, action: onAction)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(style.tint)
            }

            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(style.tint.opacity(0.35), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        }
        .frame(maxWidth: 620)
    }
}

#Preview {
    VStack(spacing: 12) {
        BannerView(
            message: "Sign in to Grok to start chatting.",
            style: .warning,
            actionTitle: "Sign in",
            onAction: {},
            onDismiss: {}
        )
        BannerView(
            message: "History restored · new agent context",
            style: .info,
            onDismiss: {}
        )
    }
    .padding()
    .preferredColorScheme(.dark)
}

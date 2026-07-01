import SwiftUI

struct SessionRowView: View {
    let session: ChatSession
    let isSelected: Bool
    var isAgentMissing: Bool = false

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(isSelected ? AppColors.accent : AppColors.secondaryText.opacity(0.35))
                .frame(width: 3)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(session.title)
                    .font(AppTypography.callout())
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.9))
                    .lineLimit(2)

                HStack(spacing: 6) {
                    if session.runtimeState == .streaming {
                        Circle()
                            .fill(AppColors.accent)
                            .frame(width: 6, height: 6)
                            .overlay {
                                Circle()
                                    .stroke(AppColors.accent.opacity(0.35), lineWidth: 3)
                                    .scaleEffect(1.6)
                            }

                        Text("Streaming")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.accent)
                    } else {
                        Text(Self.relativeFormatter.localizedString(for: session.updatedAt, relativeTo: Date()))
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                    }

                    if let agentName = session.agentName, !agentName.isEmpty {
                        Text("·")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText.opacity(0.6))

                        HStack(spacing: 4) {
                            if isAgentMissing {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.orange)
                                    .help("Agent \"\(agentName)\" is no longer available")
                            }

                            Text(agentName)
                                .font(AppTypography.caption())
                                .foregroundStyle(isAgentMissing ? .orange : AppColors.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? AppColors.sidebarSelection : Color.clear)
        )
        .contentShape(Rectangle())
    }
}
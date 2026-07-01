import SwiftUI

struct SessionRowView: View {
    let session: ChatSession
    let isSelected: Bool
    var isAgentMissing: Bool = false
    var showsProjectBadge: Bool = true

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(AppTypography.callout())
                    .fontWeight(isSelected ? .medium : .regular)
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if session.runtimeState == .streaming {
                        Circle()
                            .fill(AppColors.accent.opacity(0.8))
                            .frame(width: 5, height: 5)

                        Text("Streaming")
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.accent.opacity(0.9))
                    } else {
                        Text(Self.relativeFormatter.localizedString(for: session.updatedAt, relativeTo: Date()))
                            .font(AppTypography.caption())
                            .foregroundStyle(AppColors.secondaryText)
                    }

                    if showsProjectBadge {
                        projectBadge
                    }

                    if let agentName = session.agentName, !agentName.isEmpty {
                        Text(agentName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(isAgentMissing ? .orange : AppColors.secondaryText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(AppColors.separator.opacity(0.35))
                            .clipShape(Capsule())
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? AppColors.sidebarSelection.opacity(0.65) : Color.clear)
        )
        .contentShape(Rectangle())
    }

    private var projectBadge: some View {
        Text(projectName)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(AppColors.secondaryText.opacity(0.8))
            .lineLimit(1)
    }

    private var projectName: String {
        URL(fileURLWithPath: session.cwdPath, isDirectory: true).lastPathComponent
    }
}
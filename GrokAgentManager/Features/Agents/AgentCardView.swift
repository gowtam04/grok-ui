import SwiftUI

struct AgentCardView: View {
    let agent: AgentProfile
    let modelLabel: String
    let onEdit: () -> Void
    let onChat: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(agent.name)
                        .font(AppTypography.headline())
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    sourceBadge
                }

                Spacer(minLength: 8)

                Menu {
                    Button("Chat with Agent", systemImage: "bubble.left.and.bubble.right", action: onChat)

                    if agent.isEditable {
                        Button("Edit", systemImage: "pencil", action: onEdit)
                        Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
                        Divider()
                        Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                    } else {
                        Button("View", systemImage: "eye", action: onOpen)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AppColors.secondaryText)
                }
                .menuStyle(.borderlessButton)
                .help("Agent actions")
            }

            Text(agentDescription)
                .font(AppTypography.callout())
                .foregroundStyle(agent.description == nil ? AppColors.secondaryText.opacity(0.8) : AppColors.secondaryText)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let parseError = agent.parseError {
                Label(parseError, systemImage: "exclamationmark.triangle.fill")
                    .font(AppTypography.caption())
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Label(modelLabel, systemImage: "cpu")
                    .font(AppTypography.mono(11))
                    .foregroundStyle(AppColors.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppColors.codeBackground)
                    .clipShape(Capsule())

                Spacer()

                Button(agent.parseError != nil ? "Fix" : (agent.isEditable ? "Edit" : "View")) {
                    if agent.parseError != nil || agent.isEditable {
                        onEdit()
                    } else {
                        onOpen()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Chat") {
                    onChat()
                }
                .buttonStyle(.borderedProminent)
                .tint(AppColors.accent)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            if agent.parseError != nil || agent.isEditable {
                onEdit()
            } else {
                onOpen()
            }
        }
    }

    private var agentDescription: String {
        guard let description = agent.description, !description.isEmpty else {
            return "No description provided."
        }
        return description
    }

    private var sourceBadge: some View {
        Text(agent.source.displayName)
            .font(AppTypography.caption())
            .foregroundStyle(sourceBadgeForeground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(sourceBadgeBackground)
            .clipShape(Capsule())
    }

    private var sourceBadgeForeground: Color {
        switch agent.source {
        case .user:
            return AppColors.accent
        case .project:
            return Color(red: 0.55, green: 0.78, blue: 0.45)
        case .builtin:
            return AppColors.secondaryText
        case .plugin:
            return Color(red: 0.78, green: 0.62, blue: 0.95)
        }
    }

    private var sourceBadgeBackground: Color {
        sourceBadgeForeground.opacity(0.16)
    }
}

struct AgentCardSkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(AppColors.separator.opacity(0.5))
                    .frame(width: 120, height: 16)

                Spacer()

                Circle()
                    .fill(AppColors.separator.opacity(0.4))
                    .frame(width: 20, height: 20)
            }

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(AppColors.separator.opacity(0.35))
                .frame(height: 14)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(AppColors.separator.opacity(0.25))
                .frame(width: 180, height: 14)

            HStack {
                Capsule()
                    .fill(AppColors.separator.opacity(0.3))
                    .frame(width: 90, height: 22)

                Spacer()

                Capsule()
                    .fill(AppColors.separator.opacity(0.25))
                    .frame(width: 56, height: 24)

                Capsule()
                    .fill(AppColors.separator.opacity(0.35))
                    .frame(width: 56, height: 24)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .background(AppColors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
        .redacted(reason: .placeholder)
    }
}
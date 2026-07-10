import SwiftUI
import GrokDomain

/// Card for one agent in the inventory grid.
struct AgentCardView: View {
    let agent: AgentProfile
    var onEdit: () -> Void
    var onChat: () -> Void
    var onDuplicate: () -> Void
    var onDelete: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: iconName)
                    .font(.title3)
                    .foregroundStyle(sourceColor.opacity(0.95))
                    .frame(width: 34, height: 34)
                    .background {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(sourceColor.opacity(0.12))
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(agent.name)
                        .font(.headline)
                        .lineLimit(1)
                    sourceBadge
                }

                Spacer(minLength: 0)

                Menu {
                    if agent.isEditable {
                        Button("Edit", action: onEdit)
                    } else {
                        Button("View", action: onEdit)
                    }
                    Button("Chat with agent", action: onChat)
                    Button("Duplicate", action: onDuplicate)
                    if agent.isEditable, let onDelete {
                        Divider()
                        Button("Delete", role: .destructive, action: onDelete)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Text(agent.description?.isEmpty == false ? agent.description! : "No description")
                .font(.subheadline)
                .foregroundStyle(agent.description?.isEmpty == false ? .secondary : .tertiary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 36, alignment: .top)

            HStack(spacing: 8) {
                if let model = agent.model, !model.isEmpty {
                    Label(model, systemImage: "cpu")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background {
                            Capsule().fill(Color.primary.opacity(0.06))
                        }
                        .foregroundStyle(.secondary)
                }

                if let parseError = agent.parseError {
                    Label("Parse error", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .help(parseError)
                }

                Spacer(minLength: 0)

                Button(agent.isEditable ? "Edit" : "View", action: onEdit)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(perform: onEdit)
    }

    private var sourceBadge: some View {
        Text(sourceLabel)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(sourceColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background {
                Capsule().fill(sourceColor.opacity(0.12))
            }
    }

    private var sourceLabel: String {
        switch agent.source {
        case .user: return "User"
        case .project: return "Project"
        case .builtIn: return "Built-in"
        }
    }

    private var sourceColor: Color {
        switch agent.source {
        case .user: return .accentColor
        case .project: return .purple
        case .builtIn: return .secondary
        }
    }

    private var iconName: String {
        switch agent.source {
        case .user: return "person.crop.circle.fill"
        case .project: return "folder.fill"
        case .builtIn: return "shippingbox.fill"
        }
    }
}

#Preview {
    AgentCardView(
        agent: AgentProfile(
            name: "swift-review",
            description: "Senior macOS engineer for SwiftUI reviews and architecture notes.",
            model: "grok-build",
            tools: nil,
            disallowedTools: nil,
            extraFrontmatter: [:],
            promptBody: "",
            source: .user,
            filePath: nil,
            isEditable: true,
            parseError: nil
        ),
        onEdit: {},
        onChat: {},
        onDuplicate: {},
        onDelete: {}
    )
    .frame(width: 320)
    .padding()
    .preferredColorScheme(.dark)
}

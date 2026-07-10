import SwiftUI
import GrokStorage

/// Compact sidebar row for a persisted session.
struct SessionRowView: View {
    let summary: SessionSummary
    var isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.bubble.fill")
                .font(.callout)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.9))
                .frame(width: 22, height: 22)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.accentColor.opacity(0.14)
                                : Color.primary.opacity(0.05)
                        )
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title.isEmpty ? "Untitled" : summary.title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(projectBasename)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let agent = summary.agentName, !agent.isEmpty {
                        Text("·")
                            .font(.caption2)
                            .foregroundStyle(.quaternary)
                        Text(agent)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Text(DateFormatting.relative(summary.updatedAt))
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var projectBasename: String {
        URL(fileURLWithPath: summary.cwd).lastPathComponent
    }

    private var accessibilityLabel: String {
        var parts = [summary.title.isEmpty ? "Untitled" : summary.title, projectBasename]
        if let agent = summary.agentName { parts.append(agent) }
        parts.append(DateFormatting.relative(summary.updatedAt))
        return parts.joined(separator: ", ")
    }
}

#Preview {
    List {
        SessionRowView(
            summary: SessionSummary(
                id: UUID(),
                title: "Refactor chat layout",
                cwd: "/Users/dev/Projects/grok-ui",
                agentName: "swift-review",
                updatedAt: Date().addingTimeInterval(-3600),
                createdAt: Date().addingTimeInterval(-86400)
            ),
            isSelected: true
        )
        SessionRowView(
            summary: SessionSummary(
                id: UUID(),
                title: "New Session",
                cwd: "/Users/dev/Projects/app",
                agentName: nil,
                updatedAt: Date(),
                createdAt: Date()
            ),
            isSelected: false
        )
    }
    .listStyle(.sidebar)
    .frame(width: 260, height: 200)
    .preferredColorScheme(.dark)
}

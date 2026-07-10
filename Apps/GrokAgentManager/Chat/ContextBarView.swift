import SwiftUI
import GrokDomain

/// Compact path bar under the composer: project folder + agent + transport.
struct ContextBarView: View {
    var cwd: String?
    var projectName: String
    var isLocked: Bool
    /// Path set but missing/not a directory — warn in the chip.
    var cwdInvalid: Bool = false
    var transportKind: TransportKind?
    var agentName: String?
    var availableAgents: [AgentProfile]
    var showResumeBadge: Bool
    var onPickFolder: () -> Void
    var onSelectAgent: (String?) -> Void

    var body: some View {
        HStack(spacing: 10) {
            folderControl
            agentControl

            if showResumeBadge {
                resumeBadge
            }

            Spacer(minLength: 0)

            transportBadge
        }
        .frame(maxWidth: 640)
    }

    // MARK: - Folder

    private var folderControl: some View {
        Button(action: onPickFolder) {
            HStack(spacing: 7) {
                Image(systemName: cwdInvalid ? "folder.badge.questionmark" : "folder.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(folderIconColor)

                if let cwd {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(projectName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                            if cwdInvalid {
                                Text("Missing")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                            }
                        }
                        Text(cwd)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(cwdInvalid ? Color.orange.opacity(0.85) : Color.secondary.opacity(0.7))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    Text("Choose project folder")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                }

                lockOrChevron
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background { chipBackground(warning: cwdInvalid || cwd == nil) }
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .help(
            isLocked
                ? "Folder locked for this session"
                : (cwdInvalid
                    ? "Folder is missing or invalid — choose another"
                    : "Choose project folder")
        )
    }

    private var folderIconColor: Color {
        if cwdInvalid { return .orange }
        if cwd == nil { return .accentColor }
        return .secondary
    }

    // MARK: - Agent

    private var agentControl: some View {
        Menu {
            Button("Default agent") {
                onSelectAgent(nil)
            }
            if !availableAgents.isEmpty {
                Divider()
                ForEach(availableAgents, id: \.nameSourceKey) { agent in
                    Button {
                        onSelectAgent(agent.name)
                    } label: {
                        HStack {
                            Text(agent.name)
                            Text(sourceLabel(agent.source))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(agentName ?? "Default")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                lockOrChevron
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background { chipBackground() }
        }
        .menuStyle(.borderlessButton)
        .disabled(isLocked)
        .help(isLocked ? "Agent locked after first prompt" : "Choose agent profile")
    }

    private var lockOrChevron: some View {
        Group {
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func chipBackground(warning: Bool = false) -> some View {
        Capsule(style: .continuous)
            .fill(warning ? Color.orange.opacity(0.10) : Color.primary.opacity(0.05))
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        warning ? Color.orange.opacity(0.35) : Color.primary.opacity(0.08),
                        lineWidth: 0.5
                    )
            }
    }

    private var resumeBadge: some View {
        Label("History restored", systemImage: "clock.arrow.circlepath")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.blue.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background {
                Capsule().fill(Color.blue.opacity(0.12))
            }
            .help("Prior messages are shown; a new agent process starts on the next send.")
    }

    // MARK: - Transport

    @ViewBuilder
    private var transportBadge: some View {
        switch transportKind {
        case .acp:
            Label("ACP", systemImage: "link")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.green.opacity(0.85))
                .help("Agent Client Protocol (stdio)")
        case .streamingJson:
            Label("Fallback", systemImage: "bolt.horizontal.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.tertiary)
                .help("Streaming-json fallback transport")
        case .none:
            Label("ACP preferred", systemImage: "antenna.radiowaves.left.and.right")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.quaternary)
                .help("ACP used when available; falls back to streaming-json")
        }
    }

    private func sourceLabel(_ source: AgentSource) -> String {
        switch source {
        case .user: return "user"
        case .project: return "project"
        case .builtIn: return "built-in"
        }
    }
}

private extension AgentProfile {
    var nameSourceKey: String { "\(source.rawValue)::\(name)" }
}

#Preview {
    VStack(spacing: 12) {
        ContextBarView(
            cwd: nil,
            projectName: "No folder",
            isLocked: false,
            transportKind: nil,
            agentName: nil,
            availableAgents: [],
            showResumeBadge: false,
            onPickFolder: {},
            onSelectAgent: { _ in }
        )
        ContextBarView(
            cwd: "/Users/dev/Projects/grok-ui",
            projectName: "grok-ui",
            isLocked: true,
            transportKind: .acp,
            agentName: "swift-review",
            availableAgents: [],
            showResumeBadge: true,
            onPickFolder: {},
            onSelectAgent: { _ in }
        )
    }
    .padding()
    .preferredColorScheme(.dark)
}

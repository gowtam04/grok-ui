import SwiftUI
import GrokDomain

/// Single tool invocation row with status pill and optional subagent badge.
struct ToolCallRowView: View {
    let record: ToolCallRecord
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    statusIcon
                        .frame(width: 16, height: 16)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(record.name)
                                .font(.system(.caption, design: .monospaced).weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if record.isSubagent {
                                subagentBadge
                            }
                        }

                        if let summary = record.argumentsSummary, !summary.isEmpty, !isExpanded {
                            Text(summary)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)

                    statusPill

                    if let duration = formattedDuration {
                        Text(duration)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.quaternary)
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.quaternary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilitySummary)

            if isExpanded {
                detailBlock
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(record.isSubagent ? 0.03 : 0.045))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            record.isSubagent
                                ? Color.purple.opacity(0.22)
                                : Color.primary.opacity(0.06),
                            lineWidth: 0.5
                        )
                }
        }
        .padding(.leading, record.isSubagent ? 12 : 0)
    }

    // MARK: - Pieces

    @ViewBuilder
    private var statusIcon: some View {
        switch record.status {
        case .pending:
            Image(systemName: "circle.dotted")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .running:
            ProgressView()
                .controlSize(.mini)
        case .complete:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green.opacity(0.85))
        case .error:
            Image(systemName: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red.opacity(0.85))
        }
    }

    private var statusPill: some View {
        Text(statusLabel)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(statusTint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background {
                Capsule(style: .continuous)
                    .fill(statusTint.opacity(0.14))
            }
            .accessibilityLabel("Status: \(statusLabel)")
    }

    private var subagentBadge: some View {
        Text("subagent")
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.purple.opacity(0.95))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.purple.opacity(0.16))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.purple.opacity(0.28), lineWidth: 0.5)
                    }
            }
            .accessibilityLabel("Subagent tool call")
    }

    private var detailBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let args = record.argumentsSummary, !args.isEmpty {
                detailSection(title: "Arguments", body: args)
            }
            if let result = record.resultSummary, !result.isEmpty {
                detailSection(title: "Result", body: result)
            }
            if record.argumentsSummary == nil, record.resultSummary == nil {
                Text("No detail available")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, 24)
    }

    private func detailSection(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.quaternary)
                .tracking(0.6)
            Text(body)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Helpers

    private var statusLabel: String {
        switch record.status {
        case .pending: return "PENDING"
        case .running: return "RUNNING"
        case .complete: return "DONE"
        case .error: return "ERROR"
        }
    }

    private var statusTint: Color {
        switch record.status {
        case .pending: return .secondary
        case .running: return .orange
        case .complete: return .green
        case .error: return .red
        }
    }

    private var formattedDuration: String? {
        guard let ms = record.durationMs else { return nil }
        if ms < 1000 { return "\(ms)ms" }
        let seconds = Double(ms) / 1000.0
        return String(format: "%.1fs", seconds)
    }

    private var accessibilitySummary: String {
        var parts = ["\(record.name), \(statusLabel.lowercased())"]
        if record.isSubagent { parts.append("subagent") }
        if let ms = record.durationMs { parts.append("\(ms) milliseconds") }
        return parts.joined(separator: ", ")
    }
}

#Preview {
    VStack(spacing: 8) {
        ToolCallRowView(
            record: ToolCallRecord(
                id: "1",
                name: "read_file",
                status: .complete,
                argumentsSummary: "path: /src/App.swift",
                resultSummary: "312 lines",
                isSubagent: false,
                parentToolCallId: nil,
                startedAt: .now,
                updatedAt: .now,
                durationMs: 42
            )
        )
        ToolCallRowView(
            record: ToolCallRecord(
                id: "2",
                name: "bash",
                status: .running,
                argumentsSummary: "swift test",
                resultSummary: nil,
                isSubagent: true,
                parentToolCallId: "1",
                startedAt: .now,
                updatedAt: .now,
                durationMs: nil
            )
        )
        ToolCallRowView(
            record: ToolCallRecord(
                id: "3",
                name: "search",
                status: .error,
                argumentsSummary: "pattern: TODO",
                resultSummary: "permission denied",
                isSubagent: false,
                parentToolCallId: nil,
                startedAt: .now,
                updatedAt: .now,
                durationMs: 1200
            )
        )
    }
    .padding()
    .frame(width: 320)
    .preferredColorScheme(.dark)
}

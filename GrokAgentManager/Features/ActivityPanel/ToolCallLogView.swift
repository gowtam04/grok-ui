import SwiftUI

struct ToolCallLogView: View {
    let events: [ToolCallEvent]
    let isStreaming: Bool

    @State private var expandedEventIDs: Set<UUID> = []

    var body: some View {
        if !events.isEmpty || isStreaming {
            ActivitySectionCard(
                title: "Tools",
                symbol: "wrench.and.screwdriver",
                badge: events.isEmpty ? nil : "\(events.count)"
            ) {
                if events.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 8) {
                        ForEach(events, id: \.id) { event in
                            ToolCallRowView(
                                event: event,
                                isExpanded: expandedBinding(for: event.id)
                            )
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: 8) {
            Image(systemName: isStreaming ? "ellipsis.circle" : "tray")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColors.secondaryText.opacity(0.8))

            Text(isStreaming ? "Waiting for tool calls…" : "No tool activity yet")
                .font(AppTypography.caption())
                .foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func expandedBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { expandedEventIDs.contains(id) },
            set: { isExpanded in
                if isExpanded {
                    expandedEventIDs.insert(id)
                } else {
                    expandedEventIDs.remove(id)
                }
            }
        )
    }
}

// MARK: - Row

private struct ToolCallRowView: View {
    let event: ToolCallEvent
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: toolSymbol(for: event.toolName))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(statusColor(for: event.status))
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(event.title ?? event.toolName)
                                .font(AppTypography.callout())
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if event.isSubagent {
                                Text("subagent")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AppColors.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AppColors.accent.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                        }

                        HStack(spacing: 8) {
                            Text(event.toolName)
                                .font(AppTypography.mono(11))
                                .foregroundStyle(AppColors.secondaryText)

                            ToolStatusPill(status: event.status)

                            if let duration = durationLabel(for: event) {
                                Text(duration)
                                    .font(AppTypography.mono(11))
                                    .foregroundStyle(AppColors.secondaryText.opacity(0.85))
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AppColors.secondaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, event.isSubagent ? 10 : 0)

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let inputSummary = event.inputSummary, !inputSummary.isEmpty {
                        detailBlock(title: "Input", value: inputSummary)
                    }
                    if let outputSummary = event.outputSummary, !outputSummary.isEmpty {
                        detailBlock(title: "Output", value: outputSummary)
                    }
                }
                .padding(.leading, 28)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(AppColors.codeBackground.opacity(event.isSubagent ? 0.55 : 0.85))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(statusColor(for: event.status).opacity(0.22), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func detailBlock(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(AppColors.secondaryText)
                .tracking(0.4)

            Text(value)
                .font(AppTypography.mono(11))
                .foregroundStyle(.primary.opacity(0.9))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toolSymbol(for name: String) -> String {
        let normalized = name.lowercased()
        if normalized.contains("read") || normalized.contains("grep") || normalized.contains("search") {
            return "doc.text.magnifyingglass"
        }
        if normalized.contains("write") || normalized.contains("edit") || normalized.contains("patch") {
            return "square.and.pencil"
        }
        if normalized.contains("shell") || normalized.contains("bash") || normalized.contains("terminal") {
            return "terminal"
        }
        if normalized.contains("web") || normalized.contains("fetch") {
            return "globe"
        }
        return "gearshape.2"
    }

    private func statusColor(for status: ToolCallStatus) -> Color {
        switch status {
        case .pending:
            return AppColors.secondaryText
        case .running:
            return AppColors.accent
        case .completed:
            return Color.green.opacity(0.85)
        case .error:
            return Color.red.opacity(0.85)
        }
    }

    private func durationLabel(for event: ToolCallEvent) -> String? {
        guard let completedAt = event.completedAt else {
            return event.status == .running ? "running" : nil
        }
        let seconds = max(0, completedAt.timeIntervalSince(event.startedAt))
        if seconds < 1 {
            return "<1s"
        }
        return String(format: "%.1fs", seconds)
    }
}

// MARK: - Status Pill

struct ToolStatusPill: View {
    let status: ToolCallStatus

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(background)
            .clipShape(Capsule())
            .accessibilityLabel(accessibilityLabel)
    }

    private var label: String {
        switch status {
        case .pending: return "Pending"
        case .running: return "Running"
        case .completed: return "Done"
        case .error: return "Error"
        }
    }

    private var foreground: Color {
        switch status {
        case .pending: return AppColors.secondaryText
        case .running: return AppColors.accent
        case .completed: return Color.green.opacity(0.9)
        case .error: return Color.red.opacity(0.9)
        }
    }

    private var background: Color {
        foreground.opacity(0.14)
    }

    private var accessibilityLabel: String {
        switch status {
        case .pending: return "Tool status: pending"
        case .running: return "Tool status: running"
        case .completed: return "Tool status: completed"
        case .error: return "Tool status: error"
        }
    }
}

// MARK: - Section Card

struct ActivitySectionCard<Content: View>: View {
    let title: String
    let symbol: String
    let badge: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColors.accent.opacity(0.9))

                Text(title)
                    .font(AppTypography.headline())
                    .foregroundStyle(.primary)

                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(AppColors.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppColors.accent.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.codeBackground.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AppColors.separator, lineWidth: 1)
        }
    }
}
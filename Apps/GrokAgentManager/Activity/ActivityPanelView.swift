import SwiftUI
import GrokDomain

/// Right-rail activity: quick actions + tools / thinking / plan.
struct ActivityPanelView: View {
    @Bindable var model: ActivityPanelModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    quickActions
                    if model.hasContent {
                        activitySections
                    } else {
                        emptyState
                    }
                }
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panelBackground)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor.opacity(0.85))
            Text("Activity")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            if model.isTurnActive {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 6, height: 6)
                    Text("Live")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background {
                    Capsule(style: .continuous)
                        .fill(Color.orange.opacity(0.12))
                }
            } else if model.completedToolCount > 0 {
                Text("\(model.completedToolCount) tools")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Quick actions (stubs)

    private var quickActions: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
            spacing: 8
        ) {
            QuickActionCard(title: "Files", systemImage: "folder", tint: .blue)
            QuickActionCard(title: "Browser", systemImage: "globe", tint: .teal)
            QuickActionCard(title: "Review", systemImage: "eye", tint: .purple)
            QuickActionCard(title: "Terminal", systemImage: "terminal", tint: .green)
        }
    }

    // MARK: - Sections

    private var activitySections: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.toolCalls.isEmpty {
                sectionLabel("Tools", count: model.toolCalls.count)
                VStack(spacing: 6) {
                    // Newest first for live monitoring.
                    ForEach(model.toolCalls.reversed(), id: \.id) { record in
                        ToolCallRowView(record: record)
                    }
                }
            }

            if model.hasThinking || model.isTurnActive {
                sectionLabel("Thinking")
                ThinkingSectionView(
                    text: model.thinkingText,
                    isActive: model.isTurnActive && (model.hasThinking || model.thinkingText.isEmpty),
                    isExpanded: $model.isThinkingExpanded,
                    onToggle: { model.toggleThinkingExpanded() }
                )
            }

            if model.hasPlan, let plan = model.plan {
                sectionLabel("Plan")
                PlanChecklistView(plan: plan)
            }
        }
    }

    private func sectionLabel(_ title: String, count: Int? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.quaternary)
                .tracking(0.8)
            if let count {
                Text("\(count)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background {
                        Capsule().fill(Color.primary.opacity(0.06))
                    }
            }
            Spacer()
        }
        .padding(.top, 2)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.quaternary)
            Text("No activity yet")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text("Tool calls, thinking, and plans appear here while Grok works.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 8)
    }

    private var panelBackground: some View {
        ZStack {
            Color(nsColor: .controlBackgroundColor).opacity(0.55)
            LinearGradient(
                colors: [
                    Color.primary.opacity(0.02),
                    Color.clear,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Quick action stub

private struct QuickActionCard: View {
    let title: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Button {
            // Stub — product surface for later phases.
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                    }
            }
        }
        .buttonStyle(.plain)
        .help("\(title) — coming soon")
        .opacity(0.85)
    }
}

#Preview {
    let model = ActivityPanelModel()
    model.handle(.toolCall(ToolCallRecord(
        id: "1",
        name: "read_file",
        status: .complete,
        argumentsSummary: "App.swift",
        resultSummary: "ok",
        isSubagent: false,
        parentToolCallId: nil,
        startedAt: .now,
        updatedAt: .now,
        durationMs: 40
    )))
    model.handle(.agentThoughtChunk("Considering the module boundaries…"))
    model.handle(.plan(PlanSnapshot(items: [
        PlanItem(id: "0", content: "Inspect", status: .completed),
        PlanItem(id: "1", content: "Implement", status: .inProgress),
    ])))
    return ActivityPanelView(model: model)
        .frame(width: 320, height: 640)
        .preferredColorScheme(.dark)
}

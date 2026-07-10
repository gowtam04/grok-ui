import SwiftUI
import GrokDomain

/// Plan checklist from `plan` stream events.
struct PlanChecklistView: View {
    let plan: PlanSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 2) {
                ForEach(plan.items, id: \.id) { item in
                    PlanItemRow(item: item)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "checklist")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Plan")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(progressLabel)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.quaternary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var progressLabel: String {
        let done = plan.items.filter { $0.status == .completed }.count
        return "\(done)/\(plan.items.count)"
    }
}

// MARK: - Row

private struct PlanItemRow: View {
    let item: PlanItem

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            statusGlyph
                .frame(width: 14, height: 14)
                .padding(.top, 1)

            Text(item.content)
                .font(.caption)
                .foregroundStyle(textStyle)
                .strikethrough(item.status == .cancelled, color: .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background {
            if item.status == .inProgress {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(0.08))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.content), \(statusAccessibility)")
    }

    @ViewBuilder
    private var statusGlyph: some View {
        switch item.status {
        case .pending:
            Image(systemName: "circle")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        case .inProgress:
            Image(systemName: "circle.lefthalf.filled")
                .font(.caption2)
                .foregroundStyle(Color.accentColor)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.green.opacity(0.85))
        case .cancelled:
            Image(systemName: "minus.circle")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var textStyle: some ShapeStyle {
        switch item.status {
        case .pending: return .secondary
        case .inProgress: return .primary
        case .completed: return .secondary
        case .cancelled: return .tertiary
        }
    }

    private var statusAccessibility: String {
        switch item.status {
        case .pending: return "pending"
        case .inProgress: return "in progress"
        case .completed: return "completed"
        case .cancelled: return "cancelled"
        }
    }
}

#Preview {
    PlanChecklistView(
        plan: PlanSnapshot(items: [
            PlanItem(id: "0", content: "Inspect AuthService", status: .completed),
            PlanItem(id: "1", content: "Draft refactor plan", status: .inProgress),
            PlanItem(id: "2", content: "Implement and test", status: .pending),
            PlanItem(id: "3", content: "Old approach", status: .cancelled),
        ])
    )
    .padding()
    .frame(width: 320)
    .preferredColorScheme(.dark)
}

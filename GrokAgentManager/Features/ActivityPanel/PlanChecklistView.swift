import SwiftUI

struct PlanChecklistView: View {
    let entries: [PlanEntry]

    var body: some View {
        ActivitySectionCard(
            title: "Plan",
            symbol: "checklist",
            badge: completedCountLabel
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(sortedEntries, id: \.id) { entry in
                    PlanChecklistRow(entry: entry)
                }
            }
        }
    }

    private var sortedEntries: [PlanEntry] {
        entries.sorted { $0.sortOrder < $1.sortOrder }
    }

    private var completedCountLabel: String? {
        let completed = entries.filter { $0.status == .completed }.count
        guard !entries.isEmpty else { return nil }
        return "\(completed)/\(entries.count)"
    }
}

// MARK: - Row

private struct PlanChecklistRow: View {
    let entry: PlanEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            statusIcon
                .frame(width: 18, height: 18)

            Text(entry.content)
                .font(AppTypography.callout())
                .foregroundStyle(textColor)
                .strikethrough(entry.status == .cancelled, color: AppColors.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch entry.status {
        case .pending:
            Image(systemName: "circle")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(AppColors.secondaryText.opacity(0.75))
        case .in_progress:
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.accent)
                .symbolRenderingMode(.hierarchical)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.green.opacity(0.85))
        case .cancelled:
            Image(systemName: "xmark.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.secondaryText.opacity(0.65))
        }
    }

    private var textColor: Color {
        switch entry.status {
        case .pending, .in_progress:
            return .primary
        case .completed:
            return AppColors.secondaryText
        case .cancelled:
            return AppColors.secondaryText.opacity(0.75)
        }
    }
}
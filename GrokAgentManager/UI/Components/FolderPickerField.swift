import AppKit
import SwiftUI

struct FolderPickerField: View {
    let path: URL?
    var onSelect: (URL) -> Void

    private var displayLabel: String {
        if let path {
            return path.lastPathComponent
        }
        return "Pick project folder"
    }

    private var fullPath: String? {
        path?.path
    }

    var body: some View {
        Button(action: pickFolder) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(path == nil ? AppColors.secondaryText : AppColors.accent)

                Text(displayLabel)
                    .font(AppTypography.callout())
                    .foregroundStyle(path == nil ? AppColors.secondaryText : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppColors.secondaryText.opacity(0.7))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppColors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppColors.separator, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .help(fullPath ?? "Choose a project folder for this session")
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Project Folder"
        panel.message = "Choose the working directory for this Grok session."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.treatsFilePackagesAsDirectories = false

        if let path {
            panel.directoryURL = path
        } else {
            let defaultPath = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Projects", isDirectory: true)
            panel.directoryURL = defaultPath
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        onSelect(url)
    }
}
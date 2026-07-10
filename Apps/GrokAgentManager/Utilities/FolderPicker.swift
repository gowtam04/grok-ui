import AppKit
import Foundation

/// Thin NSOpenPanel wrapper for choosing a project working directory.
enum FolderPicker {
    /// Presents a modal directory picker. Returns the selected path, or `nil` if cancelled.
    @MainActor
    static func pickFolder(
        message: String = "Choose Project Folder",
        startingDirectory: String? = nil
    ) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Select"
        panel.message = message
        panel.directoryURL = startingDirectory.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return nil }
        return url.path
    }
}

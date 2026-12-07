// Mac only: the iPad app (BingeiPad/) leaves this file out.
#if os(macOS)
//
//  FolderOpenPanel.swift
//  Binge
//
//  The "Add Folder…" picker for library folders.
//

import AppKit

enum FolderOpenPanel {
    /// Shows the picker and returns the chosen folder, or nil if cancelled.
    @MainActor
    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Add a Library Folder"
        panel.message = "Choose a folder of TV shows on this Mac or your NAS."
        panel.prompt = "Add"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
#endif

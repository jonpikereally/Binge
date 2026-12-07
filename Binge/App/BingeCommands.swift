//
//  BingeCommands.swift
//  Binge
//
//  Menu bar items: About (with build info); File → Open Video…, Add Library
//  Folder… and Rescan Library; Help → Binge Error List.
//

import SwiftUI

struct BingeCommands: Commands {
    let player: PlayerController
    let errors: ErrorCenter
    let library: Library
    let watch: WatchProgress

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Binge") { AboutPanel.show() }
        }

        CommandGroup(replacing: .newItem) {
            OpenVideoMenuItem(player: player, watch: watch)
            AddFolderMenuItem(library: library)
            Divider()
            Button("Rescan Library") {
                Task { await library.rescan() }
            }
            .keyboardShortcut("r")
        }

        CommandGroup(replacing: .help) {
            ErrorListMenuItem(errors: errors)
        }
    }
}

/// File → Open Video… (⌘O)
private struct OpenVideoMenuItem: View {
    let player: PlayerController
    let watch: WatchProgress
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Video…") {
            openWindow(id: WindowID.main)
            if let url = VideoOpenPanel.chooseVideo() {
                watch.open(url, with: player)   // resumes if it's a library episode
            }
        }
        .keyboardShortcut("o")
    }
}

/// File → Add Library Folder… (⇧⌘O)
private struct AddFolderMenuItem: View {
    let library: Library
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Add Library Folder…") {
            openWindow(id: WindowID.main)
            guard let url = FolderOpenPanel.chooseFolder() else { return }
            Task { await library.addFolder(url) }
        }
        .keyboardShortcut("o", modifiers: [.command, .shift])
    }
}

/// Help → Binge Error List
private struct ErrorListMenuItem: View {
    let errors: ErrorCenter
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Binge Error List") {
            errors.highlightedCode = nil
            openWindow(id: WindowID.errorList)
        }
    }
}

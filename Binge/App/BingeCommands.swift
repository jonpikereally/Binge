//
//  BingeCommands.swift
//  Binge
//
//  Menu bar items: About (with build info), File → Open Video…, and
//  Help → Binge Error List.
//

import SwiftUI

struct BingeCommands: Commands {
    let player: PlayerController
    let errors: ErrorCenter

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Binge") { AboutPanel.show() }
        }

        CommandGroup(replacing: .newItem) {
            OpenVideoMenuItem(player: player)
        }

        CommandGroup(replacing: .help) {
            ErrorListMenuItem(errors: errors)
        }
    }
}

/// File → Open Video… (⌘O)
private struct OpenVideoMenuItem: View {
    let player: PlayerController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Video…") {
            openWindow(id: WindowID.main)
            if let url = VideoOpenPanel.chooseVideo() {
                player.open(url)
            }
        }
        .keyboardShortcut("o")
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

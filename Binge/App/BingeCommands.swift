//
//  BingeCommands.swift
//  Binge
//
//  Menu bar items: About (with build info) and Quit; File → Open Video…,
//  Add Library Folder… and Rescan Library; Playback (everything the player's
//  controls do); Help → Binge Error List.
//

import AppKit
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

        CommandGroup(replacing: .appTermination) {
            QuitMenuItem(errors: errors)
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

        CommandMenu("Playback") {
            PlaybackMenuItems(player: player, watch: watch)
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

/// Binge → Quit Binge (⌘Q). AppKit ignores Quit while a window has a sheet
/// open (an error message, say), so close any sheets first.
private struct QuitMenuItem: View {
    let errors: ErrorCenter

    var body: some View {
        Button("Quit Binge") {
            errors.current = nil
            for window in NSApp.windows {
                if let sheet = window.attachedSheet { window.endSheet(sheet) }
            }
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

/// The Playback menu: the player's controls as menu items, all disabled when
/// nothing is playing. The player's own keys (Space, arrows, F, M) aren't
/// given as menu shortcuts, so they never get in the way of typing.
private struct PlaybackMenuItems: View {
    let player: PlayerController
    let watch: WatchProgress

    var body: some View {
        let noMedia = !player.hasMedia
        let next = watch.episode(playing: player.currentURL).flatMap(HomeRows.episode(after:))

        Group {
            Button(player.isPlayingOrStarting ? "Pause" : "Play") { player.togglePlayPause() }
            Divider()
            Button("Skip Back 10 Seconds") { player.skip(seconds: -10) }
            Button("Skip Forward 10 Seconds") { player.skip(seconds: 10) }
            Button("Skip Back 1 Minute") { player.skip(seconds: -60) }
            Button("Skip Forward 1 Minute") { player.skip(seconds: 60) }
            Button("Start Over") { player.startOver() }
        }
        .disabled(noMedia)

        Divider()
        Button("Next Episode") {
            if let next { watch.play(next, with: player) }
        }
        .disabled(next == nil)

        Group {
            Menu("Audio") { AudioTrackItems(player: player) }
            Menu("Subtitles") { SubtitleTrackItems(player: player) }
            Divider()
            Button(player.isMuted ? "Unmute" : "Mute") { player.toggleMute() }
            Divider()
            Button("Back to Library") { player.close() }
        }
        .disabled(noMedia)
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

// Mac only: the iPad app (BingeiPad/) leaves this file out.
#if os(macOS)
//
//  BingeCommands.swift
//  Binge
//
//  Menu bar items: About (with build info), Check for Updates… and the other
//  update items, and Quit; File → Open Video…, Add Library Folder… and Rescan
//  Library; Playback (everything the player's controls do); Help → Binge
//  Error List, in the app and online.
//

import AppKit
import SwiftUI

struct BingeCommands: Commands {
    let player: PlayerController
    let errors: ErrorCenter
    let library: Library
    let watch: WatchProgress
    let updater: Updater

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Binge") { AboutPanel.show() }
            Divider()
            UpdateMenuItems(updater: updater, errors: errors)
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
            CopyAIInstructionsMenu(library: library, errors: errors)
        }

        CommandMenu("Playback") {
            PlaybackMenuItems(player: player, watch: watch)
        }

        CommandGroup(replacing: .help) {
            ErrorListMenuItem(errors: errors)
            Button("Binge Error List Online") { NSWorkspace.shared.open(ErrorHelp.publicListURL) }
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

/// File → Copy AI Instructions: for having an AI assistant sort a whole
/// media folder (MediaCatalogGuide).
private struct CopyAIInstructionsMenu: View {
    let library: Library
    let errors: ErrorCenter

    var body: some View {
        // `isScanning` is read so the list is made again after folders change.
        let _ = library.isScanning
        let folders = library.fetch(LibraryFolder.self).sorted { $0.addedAt < $1.addedAt }
        Menu("Copy AI Instructions") {
            ForEach(folders) { folder in
                Button("For “\(folder.name)”") { _ = MediaCatalogGuide.copy(folder: folder.path, errors: errors) }
            }
        }
        .disabled(folders.isEmpty)
    }
}

/// Binge → Check for Updates…, Update Source…, Binge on GitHub and the version.
/// The first item reads "Checking for Updates…" while a check runs and
/// "⬆︎ Install Update to vX…" once a newer version is out.
private struct UpdateMenuItems: View {
    let updater: Updater
    let errors: ErrorCenter
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(checkTitle) {
            Task { await updater.checkFromMenu(report: report) }
        }
        .disabled(updater.isChecking || updater.isInstalling)
        Button("Update Source…") { updater.editUpdateSource(report: report) }
            .disabled(updater.isInstalling)
        Button("Binge on GitHub") { NSWorkspace.shared.open(Updater.repositoryURL) }
        Button("Version \(AppInfo.version) (build \(AppInfo.buildNumber))") {}
            .disabled(true)
    }

    private var checkTitle: String {
        if updater.isInstalling { return "Installing Update…" }
        if updater.isChecking { return "Checking for Updates…" }
        if let newer = updater.available { return "⬆︎ Install Update to v\(newer.version)…" }
        return "Check for Updates…"
    }

    /// Errors show in the main window's error sheet, so make sure it's open.
    private func report(_ error: BingeError) {
        openWindow(id: WindowID.main)
        errors.report(error)
    }
}

/// Binge → Quit Binge (⌘Q).
private struct QuitMenuItem: View {
    let errors: ErrorCenter

    var body: some View {
        Button("Quit Binge") { AppQuit.quit(errors: errors) }
            .keyboardShortcut("q")
    }
}

enum AppQuit {
    /// AppKit ignores Quit while a window has a sheet open (an error message,
    /// say), so this closes any sheets first.
    @MainActor
    static func quit(errors: ErrorCenter) {
        errors.current = nil
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        NSApp.terminate(nil)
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
        let current = watch.episode(playing: player.currentURL)
        let previous = current.flatMap(HomeRows.episode(before:))
        let next = current.flatMap(HomeRows.episode(after:))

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
        Button("Previous Episode") {
            if let previous { watch.play(previous, with: player) }
        }
        .disabled(previous == nil)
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
            Button(player.isMinimized ? "Full Player" : "Back to Library") {
                if player.isMinimized { player.isMinimized = false } else { player.leaveForLibrary() }
            }
            Button("Stop") { player.close() }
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
#endif

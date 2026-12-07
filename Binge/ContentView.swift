//
//  ContentView.swift
//  Binge
//
//  The main window: the library browser, or the player while something is
//  playing. Drop a video on the window (or open one with Binge) to play it;
//  drop or open a folder to add it to the library.
//

import SwiftUI

struct ContentView: View {
    @Environment(PlayerController.self) private var player
    @Environment(ErrorCenter.self) private var errors
    @Environment(Library.self) private var library
    @Environment(WatchProgress.self) private var watch

    /// Where you are in the library browser. Kept here, outside the browser,
    /// so you come back to the same show after watching an episode.
    @State private var libraryPath: [LibraryRoute] = []

    var body: some View {
        @Bindable var errors = errors

        Group {
            if player.hasMedia {
                PlayerView()
                    .navigationTitle(player.title)
            } else {
                LibraryView(path: $libraryPath)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            openOrAdd(url)
            return true
        }
        .onOpenURL { url in
            // Something macOS handed to Binge: Open With, a drop on the Dock
            // icon, or `open -a Binge episode.mkv`.
            openOrAdd(url)
        }
        .sheet(item: $errors.current) { error in
            ErrorSheet(error: error)
        }
        .task {
            await library.scanOnLaunch()
        }
        .onDisappear {
            // Closing the main window stops playback.
            player.close()
        }
    }

    /// Plays a video (resuming it if it's a library episode), or adds a
    /// folder to the library.
    private func openOrAdd(_ url: URL) {
        if Self.isFolder(url) {
            Task { await library.addFolder(url) }
        } else {
            watch.open(url, with: player)
        }
    }

    /// A real folder (not an app or other package).
    private static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }
}

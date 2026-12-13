//
//  ContentView.swift
//  Binge
//
//  The main window: the library browser, or the player while something is
//  playing (in the corner of the browser if you go back to look around).
//  With more than one profile it asks who's watching first. Drop a video on the window (or open one with Binge) to play it;
//  drop or open a folder to add it to the library. On the iPad, Settings
//  opens over this as a sheet (SettingsButton).
//

import SwiftUI

struct ContentView: View {
    @Environment(PlayerController.self) private var player
    @Environment(ErrorCenter.self) private var errors
    @Environment(Library.self) private var library
    @Environment(WatchProgress.self) private var watch
    @Environment(Profiles.self) private var profiles

    /// Where you are in the library browser. Kept here, outside the browser,
    /// so you come back to the same show after watching an episode.
    @State private var libraryPath: [LibraryRoute] = []
    #if os(iOS)
    @Environment(SettingsSheet.self) private var settingsSheet
    #endif

    var body: some View {
        @Bindable var errors = errors

        Group {
            if player.hasMedia && !player.isMinimized {
                #if os(macOS)
                PlayerView()
                    .navigationTitle(player.title)
                #else
                // The stack gives the player its Back button.
                NavigationStack {
                    PlayerView()
                        .navigationTitle(player.title)
                        .navigationBarTitleDisplayMode(.inline)
                }
                #endif
            } else if profiles.needsChoice {
                ProfilePickerView()
            } else {
                LibraryView(path: $libraryPath)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if player.hasMedia && player.isMinimized { MiniPlayerView() }
        }
        .onChange(of: profiles.active?.persistentModelID) {
            libraryPath = []   // someone new starts on the home screen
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
        #if os(macOS)
        .sheet(item: $errors.current) { error in
            ErrorSheet(error: error)
        }
        #else
        // While Settings is open it shows errors itself: only one sheet can be up.
        .sheet(item: settingsSheet.isShown ? .constant(nil) : $errors.current) { error in
            ErrorSheet(error: error)
        }
        .sheet(isPresented: Bindable(settingsSheet).isShown) {
            SettingsSheetContent()
        }
        #endif
        .task {
            await library.scanOnLaunch()
            #if DEBUG && os(iOS)
            // `-TestOpenShow <key>` opens a show's page (see BingeiPadApp).
            if let key = UserDefaults.standard.string(forKey: "TestOpenShow") {
                libraryPath = [.show(key: key)]
            } else if let name = UserDefaults.standard.string(forKey: "TestOpenCategory") {
                libraryPath = [.category(name)]
            }
            #endif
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

// Mac only: the iPad app (BingeiPad/) leaves this file out.
#if os(macOS)
//
//  BingeApp.swift
//  Binge
//
//  App entry point. Creates the long-lived objects (the error centre, the
//  library database, the library, the player, watch progress, profiles,
//  artwork and the updater) and declares the windows: the main window, the Error List
//  and Settings.
//
//  `Binge --print-error-list` prints the public ERRORS.md and quits
//  (scripts/release.sh uses it).
//

import SwiftData
import SwiftUI

/// Window identifiers, used with `openWindow(id:)`.
enum WindowID {
    static let main = "main"
    static let errorList = "error-list"
}

@main
struct BingeApp: App {
    @State private var errors: ErrorCenter
    @State private var player: PlayerController
    @State private var library: Library
    @State private var watch: WatchProgress
    @State private var profiles: Profiles
    @State private var artwork: Artwork
    @State private var updater: Updater
    private let container: ModelContainer
    private let nowPlaying: NowPlaying

    init() {
        if CommandLine.arguments.contains("--print-error-list") {
            print(ErrorHelp.markdown, terminator: "")
            exit(0)
        }
        let errors = ErrorCenter()
        let container = LibraryDatabase.makeContainer(errors: errors)
        self.container = container
        _errors = State(initialValue: errors)
        let player = PlayerController(errors: errors)
        let library = Library(container: container, errors: errors)
        let watch = WatchProgress(library: library, errors: errors)
        watch.attach(to: player)
        _player = State(initialValue: player)
        // The play/pause key, headphone buttons and Control Center. Not while
        // tests run, so a test never takes those keys from the real app.
        let nowPlaying = NowPlaying(player: player)
        if !AppInfo.isRunningTests { nowPlaying.start() }
        self.nowPlaying = nowPlaying
        _library = State(initialValue: library)
        _watch = State(initialValue: watch)
        let profiles = Profiles(library: library, errors: errors)
        profiles.closePlayer = { [weak player] in player?.close() }
        _profiles = State(initialValue: profiles)
        _artwork = State(initialValue: Self.makeArtwork(library: library, errors: errors))
        let updater = Updater(errors: errors)
        if !AppInfo.isRunningTests {
            updater.reportFailedUpdateIfAny()
            updater.startAutomaticChecks()
        }
        _updater = State(initialValue: updater)
    }

    /// While tests run, artwork never touches the Keychain or the real cache.
    /// For checking artwork on screen against a stand-in TMDB, launch with
    /// `-TMDBTestServer <url> -TMDBTestKey <key>`: the key is kept in memory
    /// only, and only ever sent to that server, never to the real TMDB.
    private static func makeArtwork(library: Library, errors: ErrorCenter) -> Artwork {
        if AppInfo.isRunningTests {
            let cache = ArtworkCache(root: URL.temporaryDirectory.appending(path: "BingeTestArtwork-\(UUID().uuidString)"))
            return Artwork(library: library, errors: errors, cache: cache, secrets: MemorySecretStore(), frames: FrameGrabber())
        }
        let secrets: SecretStore
        if TMDBEndpoints.current != .live, let testKey = UserDefaults.standard.string(forKey: "TMDBTestKey") {
            secrets = MemorySecretStore(testKey)
        } else {
            secrets = KeychainSecretStore.forThisLibrary
        }
        return Artwork(library: library, errors: errors, cache: ArtworkCache(root: ArtworkCache.defaultRoot),
                       secrets: secrets, frames: FrameGrabber())
    }

    var body: some Scene {
        Window("Binge", id: WindowID.main) {
            ContentView()
                .environment(errors)
                .environment(player)
                .environment(library)
                .environment(watch)
                .environment(profiles)
                .environment(artwork)
                .modelContainer(container)
                .frame(minWidth: 640, minHeight: 360)
        }
        .defaultSize(width: 1100, height: 680)
        .commands {
            BingeCommands(player: player, errors: errors, library: library, watch: watch, updater: updater)
        }

        Window("Binge Error List", id: WindowID.errorList) {
            ErrorListView()
                .environment(errors)
        }
        .defaultSize(width: 760, height: 600)

        Settings {
            SettingsView()
                .environment(errors)
                .environment(profiles)
                .environment(library)
                .environment(artwork)
                .modelContainer(container)
        }
    }
}
#endif

//
//  BingeiPadApp.swift
//  Binge for iPad
//
//  The iPad app's entry point. It shares everything else with the Mac app
//  (the Binge/ folder): the library, the player, watch progress and artwork.
//  What's different on the iPad:
//  • Folders come from the Files picker, and Binge keeps its permission to
//    read them between launches (Support/FolderAccess.swift).
//  • No self-updater: iPadOS only installs apps through Xcode or TestFlight.
//  • Settings is a sheet behind the gear button, with an About tab in place
//    of the Mac's Binge and Help menus.
//  • Coming back to the front rescans the library (the Mac watches for NAS
//    shares mounting instead), and going to the background pauses playback
//    so your place is saved.
//

import AVFoundation
import SwiftData
import SwiftUI

@main
struct BingeiPadApp: App {
    @State private var errors: ErrorCenter
    @State private var player: PlayerController
    @State private var library: Library
    @State private var watch: WatchProgress
    @State private var profiles: Profiles
    @State private var artwork: Artwork
    @State private var settingsSheet = SettingsSheet()
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer
    private let nowPlaying: NowPlaying

    init() {
        // Sound plays with the ring/silent switch on silent, like any video app.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)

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
        _artwork = State(initialValue: Artwork(
            library: library, errors: errors,
            cache: ArtworkCache(root: ArtworkCache.defaultRoot),
            secrets: KeychainSecretStore.forThisLibrary, frames: FrameGrabber()))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(errors)
                .environment(player)
                .environment(library)
                .environment(watch)
                .environment(profiles)
                .environment(artwork)
                .environment(settingsSheet)
                .modelContainer(container)
                #if DEBUG
                .task { await runTestLaunchArguments() }
                #endif
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                // Pausing sends a snapshot, so your place is saved.
                if player.status == .playing { player.togglePlayPause() }
            case .active:
                // The NAS may have come back while Binge was away.
                Task { await library.rescanIfLaunched() }
            default:
                break
            }
        }
    }
}

#if DEBUG
extension BingeiPadApp {
    /// Debug builds only, for trying Binge in the simulator without the Files
    /// picker: `-TestLibraryFolder <path>` adds a folder (simulator apps can
    /// read the Mac's disk), `-TestPlayFile <path>` plays a file, and
    /// `-TestAddProfile <name>` adds a profile, `-TestOpenShow <key>` opens a show
    /// (`-TestOpenCategory <name>`, a category),
    /// and `-TestOpenSettings YES` opens Settings. Use with
    /// `-LibraryStorePath <file>` to keep the test library apart.
    @MainActor
    func runTestLaunchArguments() async {
        let defaults = UserDefaults.standard
        if let folder = defaults.string(forKey: "TestLibraryFolder") {
            await library.addFolder(URL(fileURLWithPath: folder))
        }
        if let file = defaults.string(forKey: "TestPlayFile") {
            watch.open(URL(fileURLWithPath: file), with: player)
            // `-TestMinimize YES`: then shrink it into the corner.
            if defaults.bool(forKey: "TestMinimize") {
                try? await Task.sleep(for: .seconds(4))
                player.leaveForLibrary()
            }
        }
        if let name = defaults.string(forKey: "TestAddProfile") {
            profiles.add(name: name)
        }
        if defaults.bool(forKey: "TestOpenSettings") {
            settingsSheet.isShown = true
        }
    }
}
#endif

/// Whether the iPad's Settings sheet is open.
@MainActor
@Observable
final class SettingsSheet {
    var isShown = false
}

/// The gear button that opens Settings.
struct SettingsButton: View {
    @Environment(SettingsSheet.self) private var settingsSheet

    var body: some View {
        Button {
            settingsSheet.isShown = true
        } label: {
            Label("Settings", systemImage: "gearshape")
        }
        .help("Library folders, playback, artwork and the error list")
    }
}

/// What the Settings sheet shows: the tabs, a Done button, and any error
/// that comes up while it's open.
struct SettingsSheetContent: View {
    @Environment(ErrorCenter.self) private var errors
    @Environment(SettingsSheet.self) private var settingsSheet

    var body: some View {
        @Bindable var errors = errors

        NavigationStack {
            SettingsView()
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { settingsSheet.isShown = false }
                    }
                }
        }
        .sheet(item: $errors.current) { error in
            ErrorSheet(error: error)
        }
    }
}

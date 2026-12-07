//
//  BingeApp.swift
//  Binge
//
//  App entry point. Creates the long-lived objects (the error centre, the
//  library database, the library, the player and watch progress) and
//  declares the windows: the main window, the Error List and Settings.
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
    private let container: ModelContainer

    init() {
        let errors = ErrorCenter()
        let container = LibraryDatabase.makeContainer(errors: errors)
        self.container = container
        _errors = State(initialValue: errors)
        let player = PlayerController(errors: errors)
        let library = Library(container: container, errors: errors)
        let watch = WatchProgress(library: library, errors: errors)
        watch.attach(to: player)
        _player = State(initialValue: player)
        _library = State(initialValue: library)
        _watch = State(initialValue: watch)
    }

    var body: some Scene {
        Window("Binge", id: WindowID.main) {
            ContentView()
                .environment(errors)
                .environment(player)
                .environment(library)
                .environment(watch)
                .modelContainer(container)
                .frame(minWidth: 640, minHeight: 360)
        }
        .defaultSize(width: 1100, height: 680)
        .commands {
            BingeCommands(player: player, errors: errors, library: library, watch: watch)
        }

        Window("Binge Error List", id: WindowID.errorList) {
            ErrorListView()
                .environment(errors)
        }
        .defaultSize(width: 760, height: 600)

        Settings {
            SettingsView()
                .environment(errors)
                .environment(library)
                .modelContainer(container)
        }
    }
}

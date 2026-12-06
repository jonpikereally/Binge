//
//  BingeApp.swift
//  Binge
//
//  App entry point. Creates the long-lived objects (the error centre and the
//  player) and declares the windows: the main window and the Error List.
//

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

    init() {
        let errors = ErrorCenter()
        _errors = State(initialValue: errors)
        _player = State(initialValue: PlayerController(errors: errors))
    }

    var body: some Scene {
        Window("Binge", id: WindowID.main) {
            ContentView()
                .environment(errors)
                .environment(player)
                .frame(minWidth: 640, minHeight: 360)
        }
        .defaultSize(width: 1100, height: 680)
        .commands {
            BingeCommands(player: player, errors: errors)
        }

        Window("Binge Error List", id: WindowID.errorList) {
            ErrorListView()
                .environment(errors)
        }
        .defaultSize(width: 760, height: 600)
    }
}

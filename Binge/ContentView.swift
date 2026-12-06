//
//  ContentView.swift
//  Binge
//
//  The main window. Milestone 1: an empty "open a video" screen, or the
//  player once a file is open. (The library and home screen replace the
//  empty screen in milestones 2 and 4.)
//

import SwiftUI

struct ContentView: View {
    @Environment(PlayerController.self) private var player
    @Environment(ErrorCenter.self) private var errors

    var body: some View {
        @Bindable var errors = errors

        Group {
            if player.hasMedia {
                PlayerView()
            } else {
                EmptyStateView()
            }
        }
        .navigationTitle(player.hasMedia ? player.title : AppInfo.name)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            player.open(url)
            return true
        }
        .onOpenURL { url in
            // A file macOS handed to Binge, e.g. `open -a Binge episode.mkv`.
            player.open(url)
        }
        .sheet(item: $errors.current) { error in
            ErrorSheet(error: error)
        }
        .onDisappear {
            // Closing the main window stops playback.
            player.close()
        }
    }
}

private struct EmptyStateView: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "play.tv")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.secondary)
            Text("Open a video to start watching")
                .font(.title2)
            Button("Open Video…") {
                if let url = VideoOpenPanel.chooseVideo() {
                    player.open(url)
                }
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            Text("or drag a video file into this window")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

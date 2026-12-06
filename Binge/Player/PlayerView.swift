//
//  PlayerView.swift
//  Binge
//
//  The video with its controls on top. Click toggles play/pause,
//  double-click toggles full screen, and the controls fade out after a few
//  seconds without mouse movement while playing.
//

import AppKit
import SwiftUI

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var keyMonitor: Any?

    /// How long the controls stay up after the mouse stops moving.
    private let controlsTimeout: Duration = .seconds(3)

    var body: some View {
        ZStack {
            VideoSurface(videoView: player.videoView)

            // Catches clicks on the video (VLC's own view ignores them).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { toggleFullScreen() }
                .onTapGesture {
                    player.togglePlayPause()
                    showControls()
                }

            if player.status == .opening {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .overlay(alignment: .bottom) {
            if controlsVisible {
                PlayerControlsView(onToggleFullScreen: toggleFullScreen)
                    .transition(.opacity)
            }
        }
        .background(.black)
        .onContinuousHover { phase in
            if case .active = phase { showControls() }
        }
        .onAppear {
            keyMonitor = PlayerKeyboard.start(player: player, onHandled: showControls)
            showControls()
        }
        .onDisappear {
            PlayerKeyboard.stop(keyMonitor)
            keyMonitor = nil
            hideTask?.cancel()
        }
        .onChange(of: player.status) { showControls() }
        .toolbar {
            // Same place as the library's own back button. Keeping a toolbar
            // here also stops the window's title bar changing height when
            // playback ends, which left a gap at the top of the library list.
            ToolbarItem(placement: .navigation) {
                Button {
                    player.close()
                } label: {
                    Label("Back to Library", systemImage: "chevron.backward")
                }
                .help("Stop and go back to the library")
            }
        }
    }

    private func toggleFullScreen() {
        player.videoView.window?.toggleFullScreen(nil)
    }

    /// Shows the controls and (re)starts the timer that hides them again.
    private func showControls() {
        if !controlsVisible {
            withAnimation(.easeOut(duration: 0.15)) { controlsVisible = true }
        }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: controlsTimeout)
            guard !Task.isCancelled, player.status == .playing else { return }
            withAnimation(.easeIn(duration: 0.4)) { controlsVisible = false }
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }
}

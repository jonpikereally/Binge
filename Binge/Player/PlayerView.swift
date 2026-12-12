//
//  PlayerView.swift
//  Binge
//
//  The video with its controls on top. Click toggles play/pause (unless
//  that's turned off in Settings → Playback). Double-click toggles full
//  screen, or play/pause if Settings → Playback says so. The controls fade out after a few
//  seconds without mouse movement while playing. On the iPad a tap does the
//  same as a click, there's no full screen (Binge already fills the screen),
//  and a hardware keyboard's keys work as on the Mac. After resuming an episode,
//  a "Start Over" button shows in the top corner for the first 10 seconds.
//  Back goes to the library with the video still playing in the corner (MiniPlayerView).
//  When an episode ends, the up-next card (UpNextView) offers the next one.
//

#if os(macOS)
import AppKit
#endif
import SwiftUI

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var keyMonitor: Any?
    @AppStorage(PlaybackSettings.clickToPauseKey) private var clickToPause = true
    @AppStorage(PlaybackSettings.doubleClickToPauseKey) private var doubleClickToPause = false

    /// How long the controls stay up after the mouse stops moving.
    private let controlsTimeout: Duration = .seconds(3)

    var body: some View {
        ZStack {
            VideoSurface(videoView: player.videoView)

            // Catches clicks on the video (VLC's own view ignores them).
            Color.clear
                .contentShape(Rectangle())
                #if os(macOS)
                .onTapGesture(count: 2) {
                    if doubleClickToPause {
                        player.togglePlayPause()
                        showControls()
                    } else {
                        toggleFullScreen()
                    }
                }
                #else
                // Only when wanted: a double-tap gesture makes every single
                // tap wait to see whether a second one follows.
                .gesture(doubleClickToPause ? TapGesture(count: 2).onEnded {
                    player.togglePlayPause()
                    showControls()
                } : nil)
                #endif
                .onTapGesture {
                    if clickToPause { player.togglePlayPause() }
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
        .overlay(alignment: .bottomTrailing) {
            UpNextOverlay()
                .padding(.trailing, 24)
                .padding(.bottom, 130)   // above the controls
        }
        .animation(.easeInOut(duration: 0.3), value: player.status == .ended)
        .overlay(alignment: .topLeading) {
            if let resumedFrom = player.resumedFromMs {
                StartOverPill(resumedFromMs: resumedFrom) { player.startOver() }
                    .padding(16)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: player.resumedFromMs == nil)
        .background(.black)
        .onContinuousHover { phase in
            if case .active = phase { showControls() }
        }
        .onAppear {
            #if os(macOS)
            keyMonitor = PlayerKeyboard.start(player: player, onHandled: showControls)
            #endif
            showControls()
        }
        .onDisappear {
            #if os(macOS)
            PlayerKeyboard.stop(keyMonitor)
            keyMonitor = nil
            #endif
            hideTask?.cancel()
        }
        #if os(iOS)
        .ignoresSafeArea()
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(action: handleKey)
        .toolbar(controlsVisible ? .visible : .hidden, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        #endif
        .onChange(of: player.status) { showControls() }
        .toolbar {
            // Same place as the library's own back button. Keeping a toolbar
            // here also stops the window's title bar changing height when
            // playback ends, which left a gap at the top of the library list.
            ToolbarItem(placement: .navigation) {
                Button {
                    player.leaveForLibrary()
                } label: {
                    Label("Back to Library", systemImage: "chevron.backward")
                }
                .help("Back to the library. What's playing carries on in the corner")
            }
        }
    }

    private func toggleFullScreen() {
        #if os(macOS)
        player.videoView.window?.toggleFullScreen(nil)
        #endif
    }

    #if os(iOS)
    /// A hardware keyboard on the iPad: the same keys as the Mac (PlayerKeyboard.swift).
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.key {
        case .space: player.togglePlayPause()
        case .leftArrow: player.skip(seconds: -10)
        case .rightArrow: player.skip(seconds: 10)
        case .downArrow: player.skip(seconds: -60)
        case .upArrow: player.skip(seconds: 60)
        default:
            guard press.characters.lowercased() == "m" else { return .ignored }
            player.toggleMute()
        }
        showControls()
        return .handled
    }
    #endif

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
            #if os(macOS)
            NSCursor.setHiddenUntilMouseMoves(true)
            #endif
        }
    }
}

/// "Resumed at 12:34 · Start Over", shown briefly after resuming an episode.
private struct StartOverPill: View {
    let resumedFromMs: Int
    var onStartOver: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("Resumed at \(TimeFormat.clock(ms: resumedFromMs))")
                .monospacedDigit()
            Button("Start Over", action: onStartOver)
                .help("Play this episode from the beginning")
        }
        .font(.callout)
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
    }
}

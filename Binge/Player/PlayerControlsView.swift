//
//  PlayerControlsView.swift
//  Binge
//
//  The control bar over the bottom of the video: title, scrub bar with
//  elapsed/remaining time, transport buttons, previous and next episode, audio and
//  subtitle tracks, volume and full screen.
//

import SwiftUI

struct PlayerControlsView: View {
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    var onToggleFullScreen: () -> Void

    /// Where the scrub bar is while it's being dragged (nil when not dragging),
    /// so playback updates don't fight the drag.
    @State private var scrubFraction: Double?

    private var shownTimeMs: Int {
        if let scrubFraction { return Int(scrubFraction * Double(player.lengthMs)) }
        return player.timeMs
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(player.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
            }

            HStack(spacing: 10) {
                Text(TimeFormat.clock(ms: shownTimeMs))
                    .monospacedDigit()
                Slider(
                    value: Binding(
                        get: { scrubFraction ?? player.fraction },
                        set: { scrubFraction = $0 }
                    ),
                    in: 0...1
                ) { isEditing in
                    if !isEditing, let target = scrubFraction {
                        player.seek(toFraction: target)
                        scrubFraction = nil
                    }
                }
                .disabled(player.lengthMs == 0)
                Text("-" + TimeFormat.clock(ms: player.lengthMs - shownTimeMs))
                    .monospacedDigit()
            }
            .font(.callout)

            HStack(spacing: 22) {
                let current = watch.episode(playing: player.currentURL)
                let previous = current.flatMap(HomeRows.episode(before:))
                let next = current.flatMap(HomeRows.episode(after:))

                // Shown whenever an episode from the library is playing, and
                // greyed out at either end of the show.
                if current != nil {
                    Button { if let previous { watch.play(previous, with: player) } } label: {
                        Image(systemName: "backward.end.fill")
                    }
                    .disabled(previous == nil)
                    .opacity(previous == nil ? 0.35 : 1)
                    .help(previous.map { "Previous episode: \($0.playerTitle)" } ?? "No previous episode")
                    .accessibilityLabel("Previous Episode")
                }

                Button { player.skip(seconds: -10) } label: {
                    Image(systemName: "gobackward.10")
                }
                .help("Back 10 seconds (←)")

                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlayingOrStarting ? "pause.fill" : "play.fill")
                        .frame(width: 28)
                }
                .font(.title)
                .help("Play or pause (Space)")

                Button { player.skip(seconds: 10) } label: {
                    Image(systemName: "goforward.10")
                }
                .help("Forward 10 seconds (→)")

                if current != nil {
                    Button { if let next { watch.play(next, with: player) } } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .disabled(next == nil)
                    .opacity(next == nil ? 0.35 : 1)
                    .help(next.map { "Next episode: \($0.playerTitle)" } ?? "No next episode")
                    .accessibilityLabel("Next Episode")
                }

                Spacer()

                Menu {
                    TrackMenuItems(player: player)
                } label: {
                    Image(systemName: player.currentSubtitleID >= 0 ? "captions.bubble.fill" : "captions.bubble")
                        .accessibilityLabel("Audio and Subtitles")
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                #endif
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Audio and subtitles")
                .accessibilityLabel("Audio and Subtitles")

                Button { player.toggleMute() } label: {
                    Image(systemName: speakerSymbol)
                        .frame(width: 24)
                }
                .help(player.isMuted ? "Unmute (M)" : "Mute (M)")
                .accessibilityLabel(player.isMuted ? "Unmute" : "Mute")

                Slider(
                    value: Binding(
                        get: { Double(player.volume) },
                        set: { player.setVolume(Int($0)) }
                    ),
                    in: 0...100
                )
                .frame(width: 110)
                .help("Volume")

                #if os(macOS)
                Button(action: onToggleFullScreen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help("Full screen (F)")
                #endif
            }
            .font(.title2)
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .padding(.bottom, 18)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
        )
        .environment(\.colorScheme, .dark)
    }

    private var speakerSymbol: String {
        if player.isMuted || player.volume == 0 { return "speaker.slash.fill" }
        return player.volume < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"
    }
}

//
//  UpNextView.swift
//  Binge
//
//  When an episode ends and its show has another (HomeRows.episode(after:)),
//  a card offers it: "Next episode in 10s" counting down, with Play Now and
//  Cancel. With autoplay off in Settings → Playback, the card waits for you.
//

import SwiftUI

/// Playback settings that aren't about watch progress.
enum PlaybackSettings {
    /// Settings → Playback → "Play the next episode automatically".
    static let autoplayKey = "playback.autoplayNext"
    /// Settings → Playback → "Click the video to play or pause". When off, a
    /// click only brings the controls back.
    static let clickToPauseKey = "playback.clickToPause"
    /// Settings → Playback → "Double-click the video to play or pause". When
    /// off, double-click is full screen on the Mac and does nothing on the
    /// iPad. Turning it on turns click-to-pause off (and the other way round),
    /// so one double-click never pauses and plays again.
    static let doubleClickToPauseKey = "playback.doubleClickToPause"
    /// How long the up-next countdown runs.
    static let countdownSeconds = 10
}

/// Shows the up-next card over the player when it's wanted.
struct UpNextOverlay: View {
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    @AppStorage(PlaybackSettings.autoplayKey) private var autoplay = true
    /// Set when you cancel the card, until playback moves on (you play
    /// this episode again, say), so it doesn't come straight back.
    @State private var cancelled = false

    var body: some View {
        Group {
            if player.status == .ended, !cancelled, let url = player.currentURL,
               let current = watch.episode(playing: url), let next = HomeRows.episode(after: current) {
                UpNextCard(next: next, autoplay: autoplay,
                           onPlay: {
                               // Stays in the corner if that's where it was.
                               let wasMinimized = player.isMinimized
                               watch.play(next, with: player)
                               player.isMinimized = wasMinimized && player.hasMedia
                           },
                           onCancel: { cancelled = true })
                    .id(url)   // a fresh countdown for each episode
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onChange(of: player.status) { _, status in
            if status != .ended { cancelled = false }
        }
    }
}

private struct UpNextCard: View {
    let next: Episode
    let autoplay: Bool
    var onPlay: () -> Void
    var onCancel: () -> Void

    @State private var secondsLeft = PlaybackSettings.countdownSeconds

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(autoplay ? "Next episode in \(secondsLeft)s" : "Next episode")
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            HStack(spacing: 10) {
                EpisodeStill(episode: next, titleFont: .caption2)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(width: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(next.seasonEpisodeLabel)
                        .font(.subheadline.weight(.semibold))
                    if let title = next.title {
                        Text(title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            HStack {
                Button("Play Now", action: onPlay)
                    .keyboardShortcut(.defaultAction)
                    .help("Play \(next.playerTitle) now")
                Button(autoplay ? "Cancel" : "Close", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .help(autoplay ? "Stay on this episode" : "Hide this")
            }
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .environment(\.colorScheme, .dark)
        .task {
            guard autoplay else { return }
            while secondsLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                withAnimation { secondsLeft -= 1 }
            }
            onPlay()
        }
    }
}

/// The audio and subtitle choices for the controls' captions button.
struct TrackMenuItems: View {
    let player: PlayerController

    var body: some View {
        Section("Audio") { AudioTrackItems(player: player) }
        Section("Subtitles") { SubtitleTrackItems(player: player) }
    }
}

/// One checkable item per audio track (also Playback → Audio).
struct AudioTrackItems: View {
    let player: PlayerController

    var body: some View {
        if player.audioTracks.isEmpty {
            Text("No audio tracks")
        }
        ForEach(player.audioTracks) { track in
            Toggle(track.name, isOn: Binding(
                get: { player.currentAudioTrackID == track.id },
                set: { if $0 { player.selectAudioTrack(track) } }
            ))
        }
    }
}

/// "Off" plus one checkable item per subtitle track (also Playback → Subtitles).
struct SubtitleTrackItems: View {
    let player: PlayerController

    var body: some View {
        Toggle("Off", isOn: Binding(
            get: { player.currentSubtitleID < 0 },
            set: { if $0 { player.selectSubtitle(nil) } }
        ))
        ForEach(player.subtitleTracks) { track in
            Toggle(track.name, isOn: Binding(
                get: { player.currentSubtitleID == track.id },
                set: { if $0 { player.selectSubtitle(track) } }
            ))
        }
    }
}

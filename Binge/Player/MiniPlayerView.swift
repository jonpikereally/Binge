//
//  MiniPlayerView.swift
//  Binge
//
//  The small player in the corner of the library, so an episode keeps
//  playing while you look around. The player's Back button shrinks it to
//  this; clicking the video makes it full size again, and ✕ stops it.
//
//  It's the same VLC player and the same video view, moved to a smaller
//  place, so nothing restarts and progress keeps being saved.
//

import SwiftUI

struct MiniPlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch

    private static let width: CGFloat = 320

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            UpNextOverlay()
            panel
        }
        .padding(20)
        .animation(.easeInOut(duration: 0.3), value: player.status == .ended)
        .onChange(of: player.status, initial: true) { _, status in
            // Nothing left to show: the last episode ended, or it wouldn't play.
            let next = watch.episode(playing: player.currentURL).flatMap(HomeRows.episode(after:))
            if status == .failed || (status == .ended && next == nil) { player.close() }
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            ZStack {
                VideoSurface(videoView: player.videoView)
                // Catches clicks on the video (VLC's own view ignores them).
                Button { player.isMinimized = false } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back to the full player")
                .accessibilityLabel("Back to the full player")
                if player.status == .opening {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: Self.width, height: Self.width * 9 / 16)
            .background(.black)

            GeometryReader { space in
                Rectangle()
                    .fill(.red)
                    .frame(width: space.size.width * player.fraction)
            }
            .frame(height: 3)
            .background(.white.opacity(0.2))
            .accessibilityHidden(true)

            HStack(spacing: 14) {
                Text(player.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .help(player.title)
                Spacer(minLength: 0)
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlayingOrStarting ? "pause.fill" : "play.fill")
                        .frame(width: 20, height: 24)
                }
                .help(player.isPlayingOrStarting ? "Pause" : "Play")
                .accessibilityLabel(player.isPlayingOrStarting ? "Pause" : "Play")
                Button { player.isMinimized = false } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 20, height: 24)
                }
                .help("Back to the full player")
                .accessibilityLabel("Back to the full player")
                Button { player.close() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 20, height: 24)
                }
                .help("Stop. Your place is saved")
                .accessibilityLabel("Stop")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: Self.width)
        .foregroundStyle(.white)
        .background(Color(white: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15)))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 5)
        .environment(\.colorScheme, .dark)
    }
}

/// Empty space at the end of a library list, so the mini player never covers
/// the last row for good.
struct MiniPlayerSpace: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        if player.hasMedia && player.isMinimized {
            Color.clear
                .frame(height: 250)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
        }
    }
}

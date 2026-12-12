//
//  ProgressViews.swift
//  Binge
//
//  The small pieces that show watch progress in the library: the watched
//  checkmark, the "12 min left" bar, the right-click items (Resume, Play from
//  Beginning, Mark as Watched/Unwatched) and the season header with its
//  "3 of 10 watched" count and Mark Season menu.
//

import SwiftUI

/// The green checkmark on a watched episode.
struct WatchedMark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.green)
            .help("Watched")
            .accessibilityLabel("Watched")
    }
}

/// A thin bar and "12 min left" for an episode you're partway through.
struct ResumeProgressLine: View {
    let episode: Episode
    var barWidth: CGFloat = 120

    var body: some View {
        HStack(spacing: 6) {
            // Drawn rather than a ProgressView: an AppKit control inside a
            // button (episode rows are buttons) hides the whole row from
            // accessibility.
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(Color.accentColor)
                        .frame(width: geometry.size.width * episode.progressFraction)
                }
            }
            .frame(width: barWidth, height: 4)
            Text(episode.timeLeftText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .help("Stopped at \(TimeFormat.clock(ms: episode.positionMs)) of \(TimeFormat.clock(ms: episode.durationMs))")
    }
}

/// Watched mark and progress bar together, for compact rows (Unsorted).
struct WatchStateLabel: View {
    let episode: Episode

    var body: some View {
        HStack(spacing: 8) {
            if episode.isInProgress { ResumeProgressLine(episode: episode, barWidth: 60) }
            if episode.isWatched { WatchedMark() }
        }
    }
}

/// Right-click items for an episode: play or resume, and the watched marks.
struct WatchMenuItems: View {
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    let episode: Episode

    var body: some View {
        if episode.isInProgress {
            Button("Resume from \(TimeFormat.clock(ms: episode.positionMs))") {
                watch.play(episode, with: player)
            }
            Button("Play from Beginning") {
                watch.play(episode, with: player, fromStart: true)
            }
        } else {
            Button("Play") { watch.play(episode, with: player) }
        }
        Divider()
        // Not while it's playing: the next save would put it straight back.
        if episode.isInProgress && !watch.isPlaying(episode, in: player) {
            Button("Remove from Continue Watching") { watch.removeFromContinueWatching(episode) }
        }
        if !episode.isWatched {
            Button("Mark as Watched") { watch.setWatched(true, for: [episode]) }
        }
        if episode.isWatched || episode.isInProgress {
            Button("Mark as Unwatched") { watch.setWatched(false, for: [episode]) }
        }
    }
}

/// "Season 2 … 3 of 10 watched ⋯" above a season's episodes.
struct SeasonHeader: View {
    @Environment(WatchProgress.self) private var watch
    /// "Season 2" or "Specials".
    let title: String
    let episodes: [Episode]

    var body: some View {
        let watched = episodes.filter(\.isWatched).count
        let anyProgress = watched > 0 || episodes.contains(where: \.isInProgress)
        HStack {
            Text(title)
            Spacer()
            Text(watched == episodes.count ? "All watched" : "\(watched) of \(episodes.count) watched")
                .font(.caption)
                .foregroundStyle(.secondary)
            Menu {
                Button("Mark \(title) as Watched") { watch.setWatched(true, for: episodes) }
                    .disabled(watched == episodes.count)
                Button("Mark \(title) as Unwatched") { watch.setWatched(false, for: episodes) }
                    .disabled(!anyProgress)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mark all of \(title) watched or unwatched")
            .accessibilityLabel("\(title) options")
        }
    }
}

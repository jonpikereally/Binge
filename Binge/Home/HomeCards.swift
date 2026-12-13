//
//  HomeCards.swift
//  Binge
//
//  The cards on the home screen: an episode card for Continue Watching and
//  Next Up, and a poster card for the All Shows grid. Pictures come from
//  ArtworkViews (TMDB, or a frame from the file).
//

import SwiftUI

// MARK: - Episode card

/// One episode in Continue Watching or Next Up. Click to play (resuming if
/// you're partway through); point at it for a ✕ that takes it out of Continue
/// Watching; right-click for that, the watched marks and Go to Show.
struct EpisodeCard: View {
    @Environment(Library.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    let episode: Episode
    /// Opens the episode's show page.
    var onGoToShow: (() -> Void)?

    static let width: CGFloat = 250
    @State private var isHovering = false

    var body: some View {
        let playable = library.isPlayable(episode)
        Button {
            watch.play(episode, with: player)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                still(playable: playable)
                Text(episode.show?.displayTitle ?? episode.fileName)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if episode.isInProgress {
                    Text(episode.timeLeftText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: Self.width, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(playable ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .help(helpText(playable: playable))
        .overlay(alignment: .topTrailing) {
            if isHovering && playable && episode.isInProgress && !watch.isPlaying(episode, in: player) {
                Button { watch.removeFromContinueWatching(episode) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove from Continue Watching. This episode will start from the beginning next time")
                .accessibilityLabel("Remove from Continue Watching")
            }
        }
        .onHover { isHovering = $0 }
        .contextMenu {
            WatchMenuItems(episode: episode)
            if let onGoToShow {
                Divider()
                Button(episode.show?.isMovie == true ? "Go to Movie" : "Go to Show", action: onGoToShow)
            }
        }
    }

    private func still(playable: Bool) -> some View {
        EpisodeStill(episode: episode)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                Text(episode.seasonEpisodeLabel)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.45), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(8)
                    .opacity(episode.seasonEpisodeLabel.isEmpty ? 0 : 1)
            }
            .overlay(alignment: .bottom) {
                if episode.isInProgress && episode.durationMs > 0 {
                    // The red bar along the bottom, as on the big streaming services.
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(.white.opacity(0.3))
                            Rectangle().fill(Color.accentColor)
                                .frame(width: geometry.size.width * episode.progressFraction)
                        }
                    }
                    .frame(height: 4)
                }
            }
            .overlay {
                if isHovering && playable {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.white, .black.opacity(0.4))
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !playable {
                    UnavailableBadge(code: library.status(of: episode.folderPath).errorCode ?? .folderOffline)
                        .padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .animation(.easeOut(duration: 0.15), value: isHovering)
    }

    /// "S2E3 · Diversity Day", or the file name for an Unsorted file.
    private var subtitle: String {
        guard episode.show != nil else { return episode.fileName }
        let label = episode.seasonEpisodeLabel
        return [label, episode.title ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func helpText(playable: Bool) -> String {
        guard playable else { return "" }
        if episode.isInProgress {
            return "Resume \(episode.playerTitle) from \(TimeFormat.clock(ms: episode.positionMs))"
        }
        return "Play \(episode.playerTitle)"
    }
}

// MARK: - Show card

/// One show or movie in a grid or row: poster, title and how much you've watched.
struct ShowCard: View {
    @Environment(Library.self) private var library
    let show: Show

    var body: some View {
        let episodes = show.presentEpisodes
        let (watched, total) = show.watchedCounts
        let playable = episodes.contains { library.isPlayable($0) }

        VStack(alignment: .leading, spacing: 6) {
            ShowPoster(show: show)
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if !playable, let folderPath = episodes.first?.folderPath {
                        UnavailableBadge(code: library.status(of: folderPath).errorCode ?? .folderOffline)
                            .padding(6)
                    } else if watched > 0 && watched == total {
                        WatchedMark()
                            .font(.title3)
                            .padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)

            // A movie's year is on the line below, where it isn't cut off.
            Text(show.isMovie ? show.title : show.displayTitle)
                .font(.headline)
                .lineLimit(1)
            Text(show.countsText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if watched > 0 && watched < total {
                // Drawn rather than a ProgressView: an AppKit control inside
                // a button's label hides the whole button from accessibility.
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(Color.accentColor)
                            .frame(width: geometry.size.width * Double(watched) / Double(total))
                    }
                }
                .frame(height: 4)
                .help("\(watched) of \(total) \(show.isMovie ? "parts" : "episodes") watched")
            }
        }
        .opacity(playable ? 1 : 0.55)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(show.displayTitle)
        .accessibilityValue(watched > 0 ? "\(show.countsText), \(watched) watched" : show.countsText)
    }
}

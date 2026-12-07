//
//  HomeCards.swift
//  Binge
//
//  The cards on the home screen: an episode card for Continue Watching and
//  Next Up, and a poster card for the All Shows grid. Until artwork arrives
//  (milestone 6) each show gets a coloured tile with its name, the colour
//  worked out from the show's name so it's the same every time.
//

import AppKit
import SwiftUI

// MARK: - Placeholder artwork

/// A coloured tile standing in for a show's poster or an episode still.
struct ArtworkPlaceholder: View {
    let title: String
    /// Used to pick the colour; the show's key, so each show keeps its colour.
    let seed: String
    var titleFont: Font = .title3

    var body: some View {
        let hue = Self.hue(for: seed)
        LinearGradient(
            colors: [Color(hue: hue, saturation: 0.55, brightness: 0.55),
                     Color(hue: (hue + 0.07).truncatingRemainder(dividingBy: 1), saturation: 0.65, brightness: 0.25)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .overlay {
            Text(title)
                .font(titleFont.weight(.bold))
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .padding(12)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        }
    }

    /// A hue from 0 to 1 that depends only on the text. (Swift's own
    /// hashValue changes every launch, so it can't be used here.)
    static func hue(for seed: String) -> Double {
        var hash: UInt32 = 2_166_136_261   // FNV-1a
        for byte in seed.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Double(hash % 360) / 360
    }
}

// MARK: - Episode card

/// One episode in Continue Watching or Next Up. Click to play (resuming if
/// you're partway through); right-click for the watched marks and Go to Show.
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
        .onHover { isHovering = $0 }
        .help(helpText(playable: playable))
        .contextMenu {
            WatchMenuItems(episode: episode)
            if let onGoToShow {
                Divider()
                Button("Go to Show", action: onGoToShow)
            }
        }
    }

    private func still(playable: Bool) -> some View {
        ArtworkPlaceholder(title: episode.show?.title ?? "Unsorted",
                           seed: episode.show?.key ?? episode.folderPath, titleFont: .headline)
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
        guard let title = episode.title else { return label }
        return "\(label) · \(title)"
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

/// One show in the All Shows grid: poster, title and how much you've watched.
struct ShowCard: View {
    @Environment(Library.self) private var library
    let show: Show

    var body: some View {
        let episodes = show.presentEpisodes
        let watched = episodes.filter(\.isWatched).count
        let playable = episodes.contains { library.isPlayable($0) }

        VStack(alignment: .leading, spacing: 6) {
            ArtworkPlaceholder(title: show.title, seed: show.key)
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if !playable, let folderPath = episodes.first?.folderPath {
                        UnavailableBadge(code: library.status(of: folderPath).errorCode ?? .folderOffline)
                            .padding(6)
                    } else if watched > 0 && watched == episodes.count {
                        WatchedMark()
                            .font(.title3)
                            .padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)

            Text(show.displayTitle)
                .font(.headline)
                .lineLimit(1)
            Text(show.countsText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if watched > 0 && watched < episodes.count {
                // Drawn rather than a ProgressView: an AppKit control inside
                // a button's label hides the whole button from accessibility.
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(Color.accentColor)
                            .frame(width: geometry.size.width * Double(watched) / Double(episodes.count))
                    }
                }
                .frame(height: 4)
                .help("\(watched) of \(episodes.count) episodes watched")
            }
        }
        .opacity(playable ? 1 : 0.55)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(show.displayTitle)
        .accessibilityValue(watched > 0 ? "\(show.countsText), \(watched) watched" : show.countsText)
    }
}

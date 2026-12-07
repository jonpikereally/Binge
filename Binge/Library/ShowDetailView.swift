//
//  ShowDetailView.swift
//  Binge
//
//  One show: a header with a Play / Resume button for the right episode (see
//  HomeRows.playTarget), then its seasons and episodes with watched marks and
//  progress bars. Click an episode to play it from where you left off; right-click to play
//  it from the beginning, mark it watched or unwatched, correct its details
//  or show the file in Finder. Each season's header can mark the whole season.
//

#if os(macOS)
import AppKit
#endif
import SwiftData
import SwiftUI

struct ShowDetailView: View {
    @Environment(Library.self) private var library
    @Query private var matches: [Show]
    @State private var editing: Episode?

    init(showKey: String) {
        _matches = Query(filter: #Predicate<Show> { $0.key == showKey })
    }

    var body: some View {
        if let show = matches.first {
            let seasons = Dictionary(grouping: show.presentEpisodes) { $0.season ?? 0 }
                .sorted { Self.seasonOrder($0.key, $1.key) }
            List {
                Section { ShowHeader(show: show) }
                ForEach(seasons, id: \.key) { season, episodes in
                    let title = season == 0 ? "Specials" : "Season \(season)"
                    Section {
                        ForEach(episodes) { episode in
                            EpisodeRow(episode: episode, onEdit: { editing = episode })
                        }
                    } header: {
                        SeasonHeader(title: title, episodes: episodes)
                    }
                }
            }
            .overlay {
                if seasons.isEmpty {
                    ContentUnavailableView("No episodes here right now", systemImage: "tv.slash",
                                           description: Text("This show's files have been moved, deleted or removed from the library."))
                }
            }
            .navigationTitle(show.displayTitle)
            .toolbar { LibraryToolbar() }
            .sheet(item: $editing) { EpisodeInfoSheet(episode: $0) }
        } else {
            ContentUnavailableView("Show not found", systemImage: "questionmark.folder",
                                   description: Text("A rescan may have renamed or removed it. Go back to see your shows."))
        }
    }

    /// Seasons in order, with Specials (season 0) last.
    static func seasonOrder(_ a: Int, _ b: Int) -> Bool {
        if a == 0 { return false }
        if b == 0 { return true }
        return a < b
    }
}

/// The top of a show's page: poster, title, counts and the Play button.
private struct ShowHeader: View {
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    let show: Show

    var body: some View {
        let episodes = show.presentEpisodes
        let watched = episodes.filter(\.isWatched).count
        HStack(alignment: .center, spacing: 18) {
            ShowPoster(show: show, titleFont: .caption)
                .aspectRatio(2 / 3, contentMode: .fit)
                .frame(width: 84)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(show.displayTitle)
                    .font(.title.weight(.bold))
                Text(watched == 0 ? show.countsText
                     : watched == episodes.count ? "\(show.countsText) · all watched"
                     : "\(show.countsText) · \(watched) watched")
                    .foregroundStyle(.secondary)
                if let target = HomeRows.playTarget(in: show) {
                    Button {
                        watch.play(target, with: player)
                    } label: {
                        Label(target.isInProgress ? "Resume \(target.seasonEpisodeLabel)" : "Play \(target.seasonEpisodeLabel)",
                              systemImage: "play.fill")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 6)
                    .help(target.isInProgress
                          ? "Resume \(target.playerTitle) from \(TimeFormat.clock(ms: target.positionMs))"
                          : "Play \(target.playerTitle)")
                }
            }
            Spacer()
        }
        .padding(.vertical, 8)
    }
}

/// One episode in a season list. Click to play (or resume).
struct EpisodeRow: View {
    @Environment(Library.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    let episode: Episode
    var onEdit: () -> Void

    var body: some View {
        let playable = library.isPlayable(episode)
        Button {
            watch.play(episode, with: player)
        } label: {
            HStack(spacing: 12) {
                Text(numberText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 34, alignment: .trailing)
                EpisodeStill(episode: episode, titleFont: .caption2)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(width: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 2) {
                    Text(episode.title ?? "Episode \(numberText)")
                    Text(episode.fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if episode.isInProgress {
                        ResumeProgressLine(episode: episode)
                            .padding(.top, 2)
                    }
                }
                Spacer()
                if episode.isWatched {
                    WatchedMark()
                }
                if episode.isManual {
                    Image(systemName: "pencil")
                        .foregroundStyle(.secondary)
                        .help("You set this episode's details by hand.")
                }
                if playable {
                    Image(systemName: "play.fill")
                        .foregroundStyle(.secondary)
                } else {
                    UnavailableBadge(code: library.status(of: episode.folderPath).errorCode ?? .folderOffline)
                }
            }
            .contentShape(Rectangle())
            .opacity(playable ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .help(playable ? helpText : "")
        .contextMenu {
            WatchMenuItems(episode: episode)
            Divider()
            Button("Edit Episode Info…", action: onEdit)
            #if os(macOS)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([episode.url])
            }
            .disabled(!playable)
            #endif
        }
    }

    private var helpText: String {
        guard episode.isInProgress else { return "Play \(episode.playerTitle)" }
        return "Resume \(episode.playerTitle) from \(TimeFormat.clock(ms: episode.positionMs))"
    }

    /// "3", or "1–2" for a double episode.
    private var numberText: String {
        guard let number = episode.number else { return "" }
        if let last = episode.lastNumber { return "\(number)–\(last)" }
        return "\(number)"
    }
}

//
//  ShowDetailView.swift
//  Binge
//
//  One show: its seasons and episodes, with watched marks and progress bars.
//  Click an episode to play it from where you left off; right-click to play
//  it from the beginning, mark it watched or unwatched, correct its details
//  or show the file in Finder. Each season's header can mark the whole season.
//

import AppKit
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
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([episode.url])
            }
            .disabled(!playable)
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

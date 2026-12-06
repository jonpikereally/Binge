//
//  ShowDetailView.swift
//  Binge
//
//  One show: its seasons and episodes. Click an episode to play it; right-click
//  to correct its details or show the file in Finder. (Milestone 3 adds
//  watched marks and progress bars here.)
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
                    Section(season == 0 ? "Specials" : "Season \(season)") {
                        ForEach(episodes) { episode in
                            EpisodeRow(episode: episode, onEdit: { editing = episode })
                        }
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

/// One episode in a season list. Click to play.
struct EpisodeRow: View {
    @Environment(Library.self) private var library
    @Environment(PlayerController.self) private var player
    let episode: Episode
    var onEdit: () -> Void

    var body: some View {
        let playable = library.isPlayable(episode)
        Button {
            library.play(episode, with: player)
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
                }
                Spacer()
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
        .help(playable ? "Play \(episode.playerTitle)" : "")
        .contextMenu {
            Button("Play") { library.play(episode, with: player) }
            Button("Edit Episode Info…", action: onEdit)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([episode.url])
            }
            .disabled(!playable)
        }
    }

    /// "3", or "1–2" for a double episode.
    private var numberText: String {
        guard let number = episode.number else { return "" }
        if let last = episode.lastNumber { return "\(number)–\(last)" }
        return "\(number)"
    }
}

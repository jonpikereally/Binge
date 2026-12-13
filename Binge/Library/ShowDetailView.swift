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
        if let show = matches.first, show.isMovie {
            MovieDetailView(show: show)
        } else if let show = matches.first {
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
                MiniPlayerSpace()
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
        HStack(alignment: .top, spacing: 18) {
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
                if let about = [show.genres, show.network].compactMap({ $0 }).joined(separator: " · ").nonEmpty {
                    Text(about)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let overview = show.overview {
                    Text(overview)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 680, alignment: .leading)
                        .padding(.top, 4)
                }
                if let cast = show.cast {
                    Text("With \(cast)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 680, alignment: .leading)
                }
                if let target = HomeRows.playTarget(in: show) {
                    Button {
                        watch.play(target, with: player)
                    } label: {
                        PlayButtonLabel(target: target)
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
            #if os(macOS)
            SeriesFileMenu(show: show)
            #endif
        }
        .padding(.vertical, 8)
    }
}

#if os(macOS)
/// The ⋯ menu on a show's page: having an AI assistant write its binge.json.
private struct SeriesFileMenu: View {
    @Environment(Library.self) private var library
    @Environment(ErrorCenter.self) private var errors
    let show: Show
    @State private var copied = false

    var body: some View {
        Menu {
            Button("Copy AI Instructions for This Series", action: copyInstructions)
            if let path = show.seriesFilePath {
                Button("Show binge.json in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
        } label: {
            Image(systemName: copied ? "checkmark.circle" : "ellipsis.circle")
                .font(.title2)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(copied ? "Copied. Paste it to an AI assistant that can read the folder, then Rescan (⌘R)"
              : "Get summaries, air dates and titles from an AI assistant")
        .accessibilityLabel("Series details")
    }

    private func copyInstructions() {
        guard let folder = SeriesFileGuide.folder(for: show, allEpisodes: library.fetch(Episode.self)) else {
            errors.report(.seriesGuideUnavailable, detail: "“\(show.title)” shares its folder with other shows.")
            return
        }
        guard let guide = SeriesFileGuide.text else {
            errors.report(.seriesGuideUnavailable, detail: "SeriesFileGuide.md isn't in the app.")
            return
        }
        Clipboard.copy(SeriesFileGuide.prompt(folder: folder, guide: guide))
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(4))
            copied = false
        }
    }
}
#endif

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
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
                Text(isMovie ? "" : numberText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: isMovie ? 0 : 34, alignment: .trailing)
                EpisodeStill(episode: episode, titleFont: .caption2)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(width: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 2) {
                    Text(rowTitle)
                    if let aired = episode.airDate.flatMap(SeriesDate.display) {
                        Text(aired)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let overview = episode.overview {
                        Text(overview)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    } else {
                        Text(episode.fileName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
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

    private var isMovie: Bool { episode.show?.isMovie == true }

    /// The episode's title, or a movie file's: "Part 2", the extra's name, or the file's.
    private var rowTitle: String {
        if let title = episode.title { return title }
        guard isMovie else { return "Episode \(numberText)" }
        let label = episode.seasonEpisodeLabel
        return label.isEmpty ? (episode.fileName as NSString).deletingPathExtension : label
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

/// "▶ Play S1E2", or "▶ Resume" for a movie. Not a Label: in a List on iPad
/// its symbol takes the accent colour, so it vanishes on the button.
struct PlayButtonLabel: View {
    let target: Episode

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "play.fill")
            Text([target.isInProgress ? "Resume" : "Play", target.seasonEpisodeLabel]
                .filter { !$0.isEmpty }.joined(separator: " "))
        }
        .padding(.horizontal, 6)
    }
}

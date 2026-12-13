//
//  MovieDetailView.swift
//  Binge
//
//  One movie (or comedy special, concert, documentary): poster, details and
//  a Play / Resume button. Its files are listed below only when there's more
//  than the movie itself: parts, another copy, or extras.
//

#if os(macOS)
import AppKit
#endif
import SwiftUI

struct MovieDetailView: View {
    let show: Show
    @State private var editing: Episode?

    var body: some View {
        let files = show.presentEpisodes
        let main = files.filter { $0.season != 0 }
        let extras = files.filter { $0.season == 0 }
        List {
            Section { MovieHeader(show: show, onEdit: { editing = $0 }) }
            if main.count > 1 {
                let hasParts = Set(main.map(\.number)).count > 1
                Section(hasParts ? "Parts" : "Copies") {
                    ForEach(main) { file in EpisodeRow(episode: file, onEdit: { editing = file }) }
                }
            }
            if !extras.isEmpty {
                Section("Extras") {
                    ForEach(extras) { file in EpisodeRow(episode: file, onEdit: { editing = file }) }
                }
            }
            MiniPlayerSpace()
        }
        .overlay {
            if files.isEmpty {
                ContentUnavailableView("This movie isn't here right now", systemImage: "film",
                                       description: Text("Its file has been moved, deleted or removed from the library."))
            }
        }
        .navigationTitle(show.displayTitle)
        .toolbar { LibraryToolbar() }
        .sheet(item: $editing) { EpisodeInfoSheet(episode: $0) }
    }
}

private struct MovieHeader: View {
    @Environment(Library.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    let show: Show
    let onEdit: (Episode) -> Void

    var body: some View {
        let target = HomeRows.playTarget(in: show)
        HStack(alignment: .top, spacing: 22) {
            ShowPoster(show: show, titleFont: .headline)
                .aspectRatio(2 / 3, contentMode: .fit)
                .frame(width: 170)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(show.displayTitle)
                    .font(.title.weight(.bold))
                let about = [show.genres, target.flatMap(length)].compactMap { $0 }.joined(separator: " · ")
                if !about.isEmpty { Text(about).foregroundStyle(.secondary) }
                if let overview = show.overview {
                    Text(overview)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 680, alignment: .leading)
                        .padding(.top, 4)
                }
                if let director = show.director { credit("Directed by \(director)") }
                if let cast = show.cast { credit("With \(cast)") }
                if let target {
                    buttons(for: target).padding(.top, 8)
                    if target.isInProgress { ResumeProgressLine(episode: target) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }

    private func credit(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 680, alignment: .leading)
    }

    @ViewBuilder
    private func buttons(for target: Episode) -> some View {
        let playable = library.isPlayable(target)
        let counts = show.watchedCounts
        HStack(spacing: 12) {
            Button {
                watch.play(target, with: player)
            } label: {
                PlayButtonLabel(target: target)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help(target.isInProgress ? "Resume \(target.playerTitle) from \(TimeFormat.clock(ms: target.positionMs))"
                  : "Play \(target.playerTitle)")
            if counts.total > 0 && counts.watched == counts.total { WatchedMark().font(.title3) }
            if !playable { UnavailableBadge(code: library.status(of: target.folderPath).errorCode ?? .folderOffline) }
            Menu {
                WatchMenuItems(episode: target)
                Divider()
                Button("Edit Info…") { onEdit(target) }
                #if os(macOS)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([target.url]) }
                    .disabled(!playable)
                #endif
            } label: {
                Image(systemName: "ellipsis.circle").font(.title2)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mark watched, edit and more")
            .accessibilityLabel("More")
        }
    }

    /// "1 h 52 min", once it's been played.
    private func length(of episode: Episode) -> String? {
        let minutes = episode.durationMs / 60_000
        guard minutes > 0 else { return nil }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}

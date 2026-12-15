//
//  ShowCardInfo.swift
//  Binge
//
//  What a poster card says about a show: its counts line, how much is
//  watched and whether it can be played. Reading that from the library means
//  going through every episode, too slow to do each time a card scrolls into
//  view, so Library works it out once for every show (ShowCardInfo.all) and
//  keeps it until something is saved (see Library.card(for:)).
//

import Foundation
import SwiftData

struct ShowCardInfo: Equatable {
    struct PosterFile: Equatable {
        var path: String
        var folderPath: String
    }

    /// "2 seasons · 22 episodes", or a movie's "1999 · Comedy".
    var countsText: String
    var watched: Int
    var total: Int
    /// The library folders its files are in, the first file's first.
    var folderPaths: [String]
    /// The file a poster frame is grabbed from: the first episode, or the
    /// first special if that's all there is.
    var posterFile: PosterFile?
    /// False when none of its files were there at the last scan.
    var isPresent: Bool

    /// `present` is the show's episodes that aren't missing or unsorted, in any order.
    @MainActor
    init(show: Show, present: [Episode]) {
        isPresent = !present.isEmpty
        let counts = Show.watchedCounts(of: present, isMovie: show.isMovie)
        watched = counts.watched
        total = counts.total
        countsText = show.countsText(present: present)
        let regular = present.filter { ($0.season ?? 0) > 0 }
        posterFile = (regular.isEmpty ? present : regular).min(by: Episode.airOrder)
            .map { PosterFile(path: $0.path, folderPath: $0.folderPath) }
        let folders = Set(present.map(\.folderPath))
        if folders.count > 1, let first = present.min(by: Episode.airOrder)?.folderPath {
            folderPaths = [first] + folders.subtracting([first]).sorted()
        } else {
            folderPaths = Array(folders)
        }
    }

    @MainActor
    init(show: Show) {
        self.init(show: show, present: show.episodes.filter { !$0.isMissing && $0.season != nil })
    }

    /// Every show's, reading all the episodes in one go: far quicker than
    /// asking each show for its own.
    @MainActor
    static func all(in context: ModelContext) -> [PersistentIdentifier: ShowCardInfo] {
        let present = FetchDescriptor<Episode>(predicate: #Predicate { !$0.isMissing && $0.season != nil })
        guard let shows = try? context.fetch(FetchDescriptor<Show>()),
              let episodes = try? context.fetch(present) else { return [:] }
        let byShow = Dictionary(grouping: episodes) { $0.show?.persistentModelID }
        return Dictionary(shows.map { show in
            (show.persistentModelID, ShowCardInfo(show: show, present: byShow[show.persistentModelID] ?? []))
        }, uniquingKeysWith: { a, _ in a })
    }
}

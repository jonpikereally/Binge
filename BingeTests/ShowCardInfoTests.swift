//
//  ShowCardInfoTests.swift
//  BingeTests
//
//  Poster cards say the same as the library does, and change when it does;
//  and the poster grid puts every title on a line.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

@MainActor
struct ShowCardInfoTests {
    private let errors = ErrorCenter(writesLog: false)
    private let library: Library

    init() { library = Library(container: LibraryDatabase.inMemory(), errors: errors) }

    private func add(_ title: String, isMovie: Bool = false, _ files: [(season: Int?, number: Int)]) throws -> Show {
        let show = Show(key: title, title: title, year: 1999)
        show.isMovie = isMovie
        show.genres = "Comedy"
        library.context.insert(show)
        for (index, file) in files.enumerated() {
            let episode = Episode(path: "/Volumes/TV/\(title)/\(index).mkv", folderPath: "/Volumes/TV",
                                  fileSize: 1, modifiedAt: .now, fingerprint: nil)
            library.context.insert(episode)
            episode.show = show
            episode.season = file.season
            episode.number = file.number
        }
        try library.context.save()
        library.cardsChanged()
        return show
    }

    /// The card matches what the show itself works out the slow way.
    private func expectMatches(_ show: Show, _ location: SourceLocation = #_sourceLocation) {
        let card = library.card(for: show)
        #expect(card.countsText == show.countsText, sourceLocation: location)
        #expect((card.watched, card.total) == show.watchedCounts, sourceLocation: location)
        #expect(card.isPresent == show.isPresent, sourceLocation: location)
        let firstEpisode = show.presentEpisodes.first { $0.season != 0 } ?? show.presentEpisodes.first
        #expect(card.posterFile?.path == firstEpisode?.path, sourceLocation: location)
        #expect(card.folderPaths.first == show.presentEpisodes.first?.folderPath, sourceLocation: location)
    }

    @Test func cardsSayWhatTheLibrarySays() throws {
        let show = try add("Show", [(1, 1), (1, 2), (2, 1), (0, 1), (nil, 1)])
        let movie = try add("Movie", isMovie: true, [(1, 1), (1, 1), (1, 2), (0, 1)])
        let gone = try add("Gone", [(1, 1)])
        gone.episodes.forEach { $0.isMissing = true }
        library.cardsChanged()
        expectMatches(show)
        expectMatches(movie)
        expectMatches(gone)
        #expect(library.card(for: show).countsText == "2 seasons · 4 episodes")
        #expect(library.card(for: movie).total == 2)
        #expect(!library.card(for: gone).isPresent)
    }

    @Test func cardsFollowWatchingAndProfiles() throws {
        let show = try add("Show", [(1, 1), (1, 2)])
        let other = try add("Other", [(1, 1)])
        let profiles = Profiles(library: library, errors: errors)
        let watch = WatchProgress(library: library, errors: errors)
        #expect(library.card(for: show).watched == 0)

        watch.setWatched(true, for: [show.presentEpisodes[0]])
        #expect(library.card(for: show).watched == 1)
        expectMatches(show)
        expectMatches(other)

        #expect(profiles.add(name: "Sam"))
        let sam = try #require(profiles.all.last)
        #expect(profiles.choose(sam))
        #expect(library.card(for: show).watched == 0)
        let me = try #require(profiles.all.first)
        #expect(profiles.choose(me))
        #expect(library.card(for: show).watched == 1)
    }

    @Test func everyTitleIsOnOneLine() {
        #expect(ShowGridRows.lines(of: 8, columns: 3) == [0..<3, 3..<6, 6..<8])
        #expect(ShowGridRows.lines(of: 0, columns: 3).isEmpty)
        #expect(ShowGridRows.lines(of: 5, columns: 0).isEmpty)
        #expect(ShowGridRows.columns(width: 0) == 0)
        #expect(ShowGridRows.columns(width: 120) == 1)
        #expect(ShowGridRows.columns(width: 1100) == 6)
    }
}

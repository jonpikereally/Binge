//
//  MediaCatalogTests.swift
//  BingeTests
//
//  Movies and categories: what names and folders say on their own, what a
//  binge.json for a whole media folder adds, and how a scan uses both
//  without losing progress. Plus what the category page shows.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

struct MovieParserTests {

    @Test(arguments: [
        ("Movies/The.Matrix.1999.1080p.BluRay.x264/the.matrix.mkv", "The Matrix", 1999 as Int?),
        ("Movies/2001 A Space Odyssey (1968) [1080p]/2001.mp4", "2001 A Space Odyssey", 1968),
        ("Movies/Blade Runner 2049 (2017).mkv", "Blade Runner 2049", 2017),
        ("Movies/The Breakfast.Club.1985.REMASTERED.1080p.BluRay.H264/x.mkv", "The Breakfast Club", 1985),
        ("Movies/The.Hunger.Games.Mockingjay.Part.2.2015.1080p.mkv", "The Hunger Games Mockingjay Part 2", 2015),
        ("Movies/_ Star Wars/Star Wars Episode 4 A New Hope (1977).mkv", "Star Wars Episode 4 A New Hope", 1977),
        ("Movies/Fight Club/Fight.Club.10th.Anniversary.Edition.1080p.mkv", "Fight Club", nil),
        ("Movies/Argo Extended Cut (2012) [1080p].mp4", "Argo", 2012),
        ("Comedy Specials/Live_at_the_Beacon.mp4", "Live at the Beacon", nil),
        ("Drive/Documentaries/Crumb (1994)/Crumb.1994.720p.mp4", "Crumb", 1994),
    ])
    func readsMovies(_ path: String, _ title: String, _ year: Int?) {
        let movie = LibraryNames.parse(path, libraryFolderName: "Media")
        #expect(movie?.isMovie == true && movie?.season == 1 && movie?.episode == 1)
        #expect(movie?.showTitle == title)
        #expect(movie?.showYear == year)
    }

    @Test func partsAndExtras() {
        let two = MovieParser.parse("Movies/Troy (2004)/Troy CD2.avi", libraryFolderName: "Media")
        #expect(two?.showTitle == "Troy" && two?.showYear == 2004 && two?.episode == 2)
        let extra = MovieParser.parse("Movies/Troy (2004)/Featurettes/Making Of.mkv", libraryFolderName: "Media")
        #expect(extra?.isExtra == true && extra?.isMovie == true && extra?.showTitle == "Troy" && extra?.episodeTitle == "Making Of")
    }

    @Test func seriesStaySeries() {
        for path in ["TV Shows/Fargo/Season 1/Fargo S01E01.mkv", "TV/Chernobyl/Episode 3.mkv",
                     "Documentaries/Ancient.Apocalypse.2022.S01/Ancient.Apocalypse.2022.S01E01.mp4",
                     "Documentaries/Planet/Season 1/02 - Two.mkv"] {
            let parsed = LibraryNames.parse(path, libraryFolderName: "Media")
            #expect(parsed != nil && parsed?.isMovie == false, "\(path)")
        }
        #expect(MovieParser.parse("Clips/Holiday 2012.mp4", libraryFolderName: "Media") == nil, "Not a movie folder")
    }

    @Test func categories() {
        #expect(MediaCategory.canonical("documentary") == "Documentaries")
        #expect(MediaCategory.canonical("Stand-Up") == "Comedy Specials")
        #expect(MediaCategory.canonical("Concerts") == "Concerts")
        #expect(["Concerts", "Documentaries", "TV Shows", "Anime", "Movies"].sorted(by: MediaCategory.inOrder)
                == ["Movies", "TV Shows", "Documentaries", "Anime", "Concerts"])
    }
}

@MainActor
@Suite(.serialized)
struct MediaCatalogTests {

    private func makeLibrary() -> (Library, ErrorCenter) {
        let errors = ErrorCenter(writesLog: false)
        return (Library(container: LibraryDatabase.inMemory(), errors: errors), errors)
    }

    private func write(_ json: String, to folder: TempFolder) throws {
        try Data(json.utf8).write(to: folder.url.appending(path: "binge.json"))
    }

    private func catalog(_ json: String) throws -> MediaCatalog {
        guard case .catalog(let catalog) = try SeriesFile.read(Data(json.utf8), path: "/Media/binge.json") else {
            throw SeriesFile.Problem(message: "not a catalog")
        }
        return catalog
    }

    private func present(_ library: Library) -> [Show] {
        library.fetch(Show.self).filter(\.isPresent).sorted { $0.title < $1.title }
    }

    private func file(_ library: Library, _ name: String) throws -> Episode {
        try #require(library.fetch(Episode.self).first { $0.fileName == name })
    }

    // MARK: Reading

    @Test func findsMoviesAndSeries() throws {
        let found = try catalog("""
        {"binge": 2, "titles": [
          {"type": "movie", "title": "Heat", "year": 1995, "category": "film", "file": "Movies/Heat/HEAT.mkv",
           "extras": ["Movies/Heat/Bonus/"], "genres": ["Crime"], "director": ["A", "B"]},
          {"type": "movie", "title": "Long", "files": ["Movies/Long 1.avi", "Movies/Long 2.avi"]},
          {"type": "series", "title": "Show", "category": "documentary", "folder": "TV/Shw"}],
         "ignore": ["Movies/junk", "x.mp4"]}
        """)
        #expect(found.problemMessage == nil && found.titleCount == 3)
        let heat = try #require(found.movie(for: "/Media/movies/heat/heat.mkv"))
        #expect(heat.movie.category == "Movies" && heat.movie.director == "A, B" && heat.role == .part(1))
        #expect(found.movie(for: "/Media/Movies/Heat/Bonus/a/b.mkv")?.role == .extra)
        #expect(found.movie(for: "/Media/Movies/Long 2.avi")?.role == .part(2))
        #expect(found.movie(for: "/Media/Movies/Heat/other.mkv") == nil)
        #expect(found.series(for: "/Media/TV/Shw/Season 1/a.mkv")?.category == "Documentaries")
        #expect(found.series(for: "/Media/TV/Shw 2/a.mkv") == nil)
        #expect(found.ignores("/Media/Movies/Junk/a.mkv") && found.ignores("/Media/x.mp4"))
        #expect(!found.ignores("/Media/Movies/Heat/heat.mkv"))
    }

    @Test func oneMistakeDoesntSpoilTheRest() throws {
        let found = try catalog("""
        {"binge": 2, "titles": [
          {"type": "movie", "title": "Good", "file": "good.mkv"},
          {"type": "movie", "title": "No File"},
          {"type": "play", "title": "Odd", "file": "odd.mkv"},
          {"type": "movie", "title": "Again", "file": "GOOD.mkv"},
          {"type": "series", "title": "Out", "folder": "../Out"}, 7]}
        """)
        #expect(found.titleCount == 1 && found.movie(for: "/Media/good.mkv")?.movie.title == "Good")
        let message = try #require(found.problemMessage)
        for expected in ["titles[1] (No File) needs a \"file\"", "titles[2] (Odd): \"type\" must be",
                         "titles[3] (Again): \"GOOD.mkv\" is listed more than once", "titles[4] (Out): \"folder\"", "titles[5] must be an object"] {
            #expect(message.contains(expected), "\(expected) not in:\n\(message)")
        }
    }

    /// The example given to assistants has to be one Binge accepts.
    @Test func theBundledInstructionsHaveAWorkingExample() throws {
        let guide = try #require(MediaCatalogGuide.text)
        let start = try #require(guide.range(of: "```json\n"))
        let end = try #require(guide.range(of: "```", range: start.upperBound..<guide.endIndex))
        let example = try catalog(String(guide[start.upperBound..<end.lowerBound]))
        #expect(example.problemMessage == nil && example.titleCount == 4)
    }

    // MARK: Scanning

    @Test func foldersAloneSortAMediaFolder() async throws {
        let media = try TempFolder("Media")
        defer { media.delete() }
        try media.add("Movies/Fargo (1996).mkv")
        try media.add("TV Shows/Fargo/Season 1/Fargo S01E01.mkv")
        try media.add("Comedy Specials/Some_Special.mp4")
        try media.add("Documentaries/Docu/Docu S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(media.url)
        let groups = CategoryRules.grouped(library.fetch(Show.self))
        #expect(groups.map(\.name) == ["Movies", "TV Shows", "Comedy Specials", "Documentaries"])
        #expect(groups.map { $0.shows.map(\.title) } == [["Fargo"], ["Fargo"], ["Some Special"], ["Docu"]])
        #expect(try file(library, "Fargo (1996).mkv").playerTitle == "Fargo")
    }

    @Test func aCatalogNamesAndSortsEverythingAndKeepsProgress() async throws {
        let media = try TempFolder("Media")
        defer { media.delete() }
        try media.add("Movies/hmwrk_sd.mkv")
        try media.add("Movies/promo.mp4")
        try media.add("Movies/Bonus stuff/Part 1.mkv")
        try media.add("TV Shows/Shw/Season 1/Shw.S01E01.mkv")
        try media.add("TV Shows/Shw/Season 1/Shw.S01E02.mkv")
        let (library, errors) = makeLibrary()
        await library.addFolder(media.url)
        try file(library, "hmwrk_sd.mkv").positionMs = 9_000

        try write("""
        {"binge": 2, "titles": [
          {"type": "movie", "title": "Homework", "year": 1998, "category": "Documentaries", "file": "Movies/hmwrk_sd.mkv",
           "extras": ["Movies/Bonus stuff"], "overview": "About homework.", "genres": ["School"], "cast": ["A"]},
          {"type": "series", "title": "The Show", "year": 2005, "category": "TV Shows", "folder": "TV Shows/Shw", "overview": "A show."}],
         "ignore": ["Movies/promo.mp4"]}
        """, to: media)
        await library.rescan()
        #expect(errors.current == nil && library.seriesFileProblems.isEmpty)
        #expect(present(library).map(\.displayTitle) == ["Homework (1998)", "The Show (2005)"])
        let movie = try #require(present(library).first)
        #expect(movie.isMovie && movie.categoryName == "Documentaries" && movie.overview == "About homework.")
        #expect(try file(library, "hmwrk_sd.mkv").positionMs == 9_000)
        let extra = try file(library, "Part 1.mkv")
        #expect(extra.show === movie && extra.season == 0 && extra.number == 1)
        #expect(try file(library, "promo.mp4").isMissing, "Hidden")
        #expect(movie.watchedCounts.total == 1, "Extras don't count")

        // Dropped from the file: back to its name, and the details go.
        try write(#"{"binge": 2, "titles": [{"type": "series", "title": "The Show", "year": 2005, "folder": "TV Shows/Shw"}]}"#, to: media)
        await library.rescan()
        let back = try #require(try file(library, "hmwrk_sd.mkv").show)
        #expect(back.title == "Hmwrk Sd" && back.categoryName == "Movies" && back.overview == nil)
        #expect(try file(library, "Shw.S01E02.mkv").show?.overview == nil)
    }

    @Test func aSeriesOwnFileWinsButTheCatalogPicksTheCategory() async throws {
        let media = try TempFolder("Media")
        defer { media.delete() }
        try media.add("TV Shows/Shw/Shw.S01E01.mkv")
        try Data(#"{"title": "Own Title", "episodes": [{"season": 1, "episode": 1, "title": "Pilot"}]}"#.utf8)
            .write(to: media.url.appending(path: "TV Shows/Shw/binge.json"))
        try write(#"{"binge": 2, "titles": [{"type": "series", "title": "Other", "category": "Anime", "folder": "TV Shows/Shw"}]}"#, to: media)
        let (library, _) = makeLibrary()
        await library.addFolder(media.url)
        let episode = try file(library, "Shw.S01E01.mkv")
        #expect(episode.show?.title == "Own Title" && episode.title == "Pilot" && episode.show?.category == "Anime")
    }

    @Test func addingTheFolderAboveTakesInTheOnesInside() async throws {
        let media = try TempFolder("Media")
        defer { media.delete() }
        try media.add("TV Shows/Show/Season 1/Show S01E01.mkv")
        try media.add("Movies/Heat (1995).mkv")
        let (library, errors) = makeLibrary()
        await library.addFolder(media.url.appending(path: "TV Shows/Show"))
        let episode = try file(library, "Show S01E01.mkv")
        episode.isWatched = true
        episode.positionMs = 5
        let id = episode.persistentModelID

        #expect(await library.addFolder(media.url))
        #expect(errors.current == nil)
        #expect(library.fetch(LibraryFolder.self).map(\.path) == [media.path])
        let after = try file(library, "Show S01E01.mkv")
        #expect(after.persistentModelID == id && after.isWatched && after.positionMs == 5 && after.folderPath == media.path)
        #expect(library.fetch(Episode.self).count == 2)
        #expect(present(library).map(\.title) == ["Heat", "Show"])
    }

    @Test func twoCopiesAreOneMovieAndPartsPlayOn() async throws {
        let media = try TempFolder("Media")
        defer { media.delete() }
        try media.add("Movies/Heat.1995.1080p.mkv")
        try media.add("Movies/Heat.1995.2160p.mkv")
        try media.add("Movies/Troy (2004) CD1.avi")
        try media.add("Movies/Troy (2004) CD2.avi")
        let (library, _) = makeLibrary()
        await library.addFolder(media.url)
        #expect(present(library).map(\.title) == ["Heat", "Troy"])
        let copy = try file(library, "Heat.1995.1080p.mkv")
        #expect(HomeRows.episode(after: copy) == nil, "The other copy doesn't play next")
        copy.isWatched = true
        let heat = try #require(copy.show)
        #expect(heat.watchedCounts == (1, 1))
        #expect(HomeRows.nextEpisode(in: heat) == nil)

        let one = try file(library, "Troy (2004) CD1.avi")
        #expect(one.seasonEpisodeLabel == "Part 1")
        #expect(HomeRows.episode(after: one)?.fileName == "Troy (2004) CD2.avi")
        one.isWatched = true
        #expect(HomeRows.nextEpisode(in: try #require(one.show))?.seasonEpisodeLabel == "Part 2")
    }

    @Test func aFileCanBeSetAsAMovieByHand() async throws {
        let media = try TempFolder("Media")
        defer { media.delete() }
        try media.add("Stuff/thing.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(media.url)
        let thing = try file(library, "thing.mkv")
        #expect(thing.show == nil)
        library.setManualInfo(for: thing, showName: "The Thing (1982)", season: 1, number: 1, title: nil, isMovie: true)
        await library.rescan()
        #expect(thing.show?.isMovie == true && thing.show?.displayTitle == "The Thing (1982)")
        #expect(thing.show?.categoryName == "Movies")
    }

    /// About the size of a full media drive: 500 movies and 70 series.
    @Test func aBigLibraryIsQuick() async throws {
        let (library, _) = makeLibrary()
        library.context.insert(LibraryFolder(path: "/M"))
        var files: [ScannedFile] = []
        func add(_ path: String) {
            files.append(ScannedFile(path: "/M/" + path, folderPath: "/M", relativePath: path, size: 1,
                                     modifiedAt: .distantPast, fingerprint: path))
        }
        for movie in 1...500 { add("Movies/Film \(movie) (\(1950 + movie % 70)).mkv") }
        for show in 1...70 { for number in 1...50 { add("TV Shows/Saga \(show)/Season 1/S01E\(number).mkv") } }
        let clock = ContinuousClock()
        let first = clock.measure { library.apply(["/M": .scanned(files: files, unreadable: [], remountURL: nil)]) }
        let again = clock.measure { library.apply(["/M": .scanned(files: files, unreadable: [], remountURL: nil)]) }
        let home = clock.measure {
            let groups = CategoryRules.grouped(library.fetch(Show.self))
            #expect(groups.map(\.shows.count) == [500, 70])
        }
        for episode in library.fetch(Episode.self).prefix(400) { episode.isWatched = true }
        let watched = library.fetch(Episode.self).filter(\.isWatched)
        let next = clock.measure { _ = HomeRows.nextUp(after: watched) }
        #expect(next < .seconds(2))
        let homeAgain = clock.measure {
            _ = CategoryRules.grouped(library.fetch(Show.self))
        }
        #expect(first < .seconds(20) && again < .seconds(10) && home < .seconds(2) && homeAgain < .seconds(2))
    }

    // MARK: The category page

    @Test func searchGenreAndOrder() {
        func movie(_ title: String, _ year: Int?, _ genres: String?, cast: String? = nil) -> Show {
            let show = Show(key: title, title: title, year: year)
            show.genres = genres
            show.cast = cast
            return show
        }
        let shows = [movie("The Zebra", 1990, "Comedy, Drama"), movie("Alpha", 2001, "Drama", cast: "Zoë Example"), movie("Beta", nil, nil)]
        func titles(_ shows: [Show]) -> [String] { shows.map(\.title) }
        #expect(titles(CategoryRules.sorted(shows, by: .title)) == ["Alpha", "Beta", "The Zebra"])
        #expect(titles(CategoryRules.sorted(shows, by: .newest)) == ["Alpha", "The Zebra", "Beta"])
        #expect(titles(CategoryRules.sorted(shows, by: .oldest)) == ["The Zebra", "Alpha", "Beta"])
        #expect(titles(CategoryRules.matching(shows, search: "", genre: "Drama")) == ["The Zebra", "Alpha"])
        #expect(titles(CategoryRules.matching(shows, search: "zoe", genre: nil)) == ["Alpha"])
        #expect(titles(CategoryRules.matching(shows, search: "zebra 1990", genre: nil)) == ["The Zebra"])
    }
}

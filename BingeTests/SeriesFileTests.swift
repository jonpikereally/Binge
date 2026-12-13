//
//  SeriesFileTests.swift
//  BingeTests
//
//  binge.json: what's read, what's refused and why, and how a scan uses it
//  without ever losing progress or anything set by hand.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

@MainActor
@Suite(.serialized)
struct SeriesFileTests {

    private func read(_ json: String) throws -> SeriesFile {
        guard case .series(let file) = try SeriesFile.read(Data(json.utf8), path: "/TV/Show/binge.json") else {
            throw SeriesFile.Problem(message: "not a series")
        }
        return file
    }

    private func problem(_ json: String) -> String {
        do {
            _ = try read(json)
            return ""
        } catch {
            return (error as? SeriesFile.Problem)?.message ?? "\(error)"
        }
    }

    private func makeLibrary() -> (Library, ErrorCenter) {
        let errors = ErrorCenter(writesLog: false)
        return (Library(container: LibraryDatabase.inMemory(), errors: errors), errors)
    }

    private func write(_ json: String, to folder: TempFolder, _ path: String) throws {
        let file = folder.url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file)
    }

    private func episode(_ library: Library, _ fileName: String) throws -> Episode {
        try #require(library.fetch(Episode.self).first { $0.fileName == fileName })
    }

    // MARK: Reading

    @Test func readsEverything() throws {
        let file = try read("""
        {"binge": 1, "title": " Show ", "year": 2009, "overview": "About it.", "genres": ["Comedy", "Drama"],
         "network": "NBC", "cast": ["A as B", {"name": "C", "character": "D"}], "poster": "poster.jpg", "somethingNew": {},
         "episodes": [{"file": "./Season 1/a.mkv", "season": 1, "episode": "2", "lastEpisode": 3,
                       "title": "T", "overview": "O", "airDate": "2009-09-17"},
                      {"season": 0, "episode": 1, "title": null}]}
        """)
        #expect(file.title == "Show" && file.year == 2009 && file.network == "NBC")
        #expect(file.genres == ["Comedy", "Drama"])
        #expect(file.cast == ["A as B", "C as D"])
        #expect(file.posterPath == "/TV/Show/poster.jpg")
        let entry = try #require(file.entry(forFile: "/TV/Show/season 1/A.mkv"))
        #expect(entry.season == 1 && entry.episode == 2 && entry.lastEpisode == 3)
        #expect(entry.airDate == "2009-09-17")
        #expect(file.entry(season: 0, episode: 1) != nil)
    }

    @Test func accentsMatchHoweverTheyreStored() throws {
        let file = try read(#"{"title": "S", "episodes": [{"file": "Poké.mkv", "season": 1, "episode": 1}]}"#)
        #expect(file.entry(forFile: "/TV/Show/Poke\u{301}.mkv") != nil)
    }

    @Test func saysWhatsWrongAndWhere() {
        #expect(problem("{oops").contains("isn't valid JSON"))
        #expect(problem("[]").contains("one JSON object"))
        #expect(problem("{}").contains("\"title\" is missing"))
        #expect(problem(#"{"binge": 3, "title": "S"}"#).contains("format 3"))
        #expect(problem(#"{"title": "S", "episodes": {}}"#).contains("must be a list"))
        #expect(problem(#"{"title": "S", "episodes": [{"file": "a.mkv", "season": 1}]}"#).contains("episodes[0] needs both"))
        #expect(problem(#"{"title": "S", "episodes": [{"season": true, "episode": 1}]}"#).contains("episodes[0]: \"season\" must be a whole number"))
        #expect(problem(#"{"title": "S", "episodes": [{"season": 1, "episode": 1, "airDate": "Sept 17"}]}"#).contains("2009-09-17"))
        #expect(problem(#"{"title": "S", "episodes": [{"season": 1, "episode": 1, "airDate": "2009-13-45"}]}"#).contains("airDate"))
        #expect(problem(#"{"title": "S", "episodes": [{"season": 1, "episode": 5, "lastEpisode": 2}]}"#).contains("lastEpisode"))
        #expect(problem(#"{"title": "S", "episodes": [{"file": "a.mkv", "season": 1, "episode": 1}, {"file": "A.mkv", "season": 1, "episode": 2}]}"#)
            .contains("more than once"))
    }

    @Test func pathsCantLeaveTheFolder() {
        for path in ["/etc/passwd", "../other.jpg", "a/../../b.jpg", "~/x.jpg", "https://example.com/p.jpg"] {
            #expect(problem(#"{"title": "S", "poster": "\#(path)"}"#).contains("relative to the folder"), "\(path)")
        }
    }

    /// The example given to assistants has to be one Binge accepts.
    @Test func theBundledInstructionsHaveAWorkingExample() throws {
        let guide = try #require(SeriesFileGuide.text)
        let start = try #require(guide.range(of: "```json\n"))
        let end = try #require(guide.range(of: "```", range: start.upperBound..<guide.endIndex))
        let file = try read(String(guide[start.upperBound..<end.lowerBound]))
        #expect(file.title == "Example Show")
        #expect(file.entry(season: 1, episode: 2)?.lastEpisode == 3)
        #expect(SeriesFileGuide.prompt(folder: "/TV/Show", guide: guide).contains("/TV/Show"))
    }

    // MARK: Scanning

    @Test func aScanUsesItAndDeletingItGoesBack() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Shw/Season 1/Shw.S01E01.mkv")
        try tv.add("Shw/Season 1/Shw.S01E02.mkv")
        try tv.add("Shw/Extras/Making of.mkv")
        try tv.add("Other/Season 1/Other.S01E01.mkv")
        let (library, errors) = makeLibrary()
        await library.addFolder(tv.url)
        let one = try episode(library, "Shw.S01E01.mkv")
        one.positionMs = 5_000
        #expect(one.show?.title == "Shw")

        try write("""
        {"binge": 1, "title": "The Show", "year": 2009, "overview": "About.", "genres": ["Comedy"], "cast": ["A", "B"],
         "episodes": [{"file": "Season 1/Shw.S01E01.mkv", "season": 1, "episode": 1, "title": "Pilot", "overview": "First.", "airDate": "2009-09-17"},
                      {"file": "Extras/Making of.mkv", "season": 0, "episode": 1, "title": "Making Of"}]}
        """, to: tv, "Shw/binge.json")
        await library.rescan()

        let show = try #require(one.show)
        #expect(show.title == "The Show" && show.year == 2009 && show.overview == "About.")
        #expect(show.genres == "Comedy" && show.cast == "A, B")
        #expect(one.title == "Pilot" && one.overview == "First." && one.airDate == "2009-09-17")
        #expect(one.positionMs == 5_000, "Progress stays")
        #expect(try episode(library, "Making of.mkv").seasonEpisodeLabel == "Special 1")
        let two = try episode(library, "Shw.S01E02.mkv")
        #expect(two.show === show && two.number == 2, "A video it doesn't list still joins the show")
        #expect(try episode(library, "Other.S01E01.mkv").show?.title == "Other")
        #expect(library.seriesFileProblems.isEmpty && errors.current == nil)
        #expect(library.fetch(Show.self).count == 2, "The old name is gone")

        try tv.remove("Shw/binge.json")
        await library.rescan()
        #expect(one.show?.title == "Shw" && one.overview == nil && one.airDate == nil && one.positionMs == 5_000)
        let extra = try episode(library, "Making of.mkv")
        #expect(extra.show === one.show && extra.title == "Making of", "Back to being an extra, by its file name")
    }

    @Test func aDeletedFileClearsAShowThatKeepsItsName() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Show.S01E01.mkv")
        try write(#"{"title": "Show", "overview": "About."}"#, to: tv, "Show/binge.json")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let show = try #require(library.fetch(Show.self).first)
        #expect(show.overview == "About.")
        try tv.remove("Show/binge.json")
        await library.rescan()
        #expect(show.overview == nil && show.seriesFilePath == nil)
    }

    @Test func aBrokenFileKeepsTheDetailsAndSaysWhy() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Shw/Shw.S01E01.mkv")
        try write(#"{"title": "The Show", "overview": "About.", "episodes": [{"season": 1, "episode": 1, "title": "Pilot"}]}"#,
                  to: tv, "Shw/binge.json")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)

        try write("{half", to: tv, "Shw/binge.json")
        try tv.add("Shw/Shw.S01E02.mkv")
        await library.rescan()
        let one = try episode(library, "Shw.S01E01.mkv")
        #expect(one.show?.title == "The Show" && one.show?.overview == "About." && one.title == "Pilot")
        #expect(try episode(library, "Shw.S01E02.mkv").number == 2, "New files go by their names")
        #expect(library.seriesFileProblems.count == 1)
        #expect(library.seriesFileProblems.first?.message.contains("valid JSON") == true)
    }

    @Test func handSetDetailsWin() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Show.S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let one = try episode(library, "Show.S01E01.mkv")
        library.setManualInfo(for: one, showName: "Mine", season: 4, number: 9, title: "Hand")
        try write(#"{"title": "Show", "episodes": [{"file": "Show.S01E01.mkv", "season": 1, "episode": 1, "title": "Pilot", "overview": "First."}]}"#,
                  to: tv, "Show/binge.json")
        await library.rescan()
        #expect(one.show?.title == "Mine" && one.season == 4 && one.title == "Hand")
        #expect(one.overview == "First.")
        library.clearManualInfo(for: one)
        #expect(one.show?.title == "Show" && one.season == 1 && one.title == "Pilot")
    }

    @Test func worksWhenTheLibraryFolderIsTheShow() async throws {
        let tv = try TempFolder("Community")
        defer { tv.delete() }
        try tv.add("Season 6/Community S06E08.mp4")
        try write(#"{"title": "Community", "year": 2009, "episodes": [{"file": "Season 6/Community S06E08.mp4", "season": 6, "episode": 8, "title": "T"}]}"#,
                  to: tv, "binge.json")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        #expect(try episode(library, "Community S06E08.mp4").title == "T")
    }

    @Test func instructionsPointAtTheSeriesOwnFolder() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        try tv.add("Show/Season 2/Show.S02E01.mkv")
        try tv.add("Solo/Season 1/Solo.S01E01.mkv")
        try tv.add("Loose.S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let all = library.fetch(Episode.self)
        func folder(_ title: String) throws -> String? {
            let show = try #require(library.fetch(Show.self).first { $0.title == title })
            return SeriesFileGuide.folder(for: show, allEpisodes: all)
        }
        #expect(try folder("Show") == tv.path + "/Show")
        #expect(try folder("Solo") == tv.path + "/Solo")
        #expect(try folder("Loose") == nil, "It shares the library folder with the others")
    }

    @Test func theNearestFileWins() {
        func found(_ path: String) -> ScannedSeriesFile {
            ScannedSeriesFile(path: path, result: .failure(.init(message: "")))
        }
        var index = SeriesFileIndex([found("/TV/binge.json"), found("/TV/A/binge.json")])
        #expect(index.covering("/TV/A/Season 1/x.mkv", libraryFolder: "/TV")?.path == "/TV/A/binge.json")
        #expect(index.covering("/TV/B/x.mkv", libraryFolder: "/TV")?.path == "/TV/binge.json")
        #expect(index.covering("/Other/x.mkv", libraryFolder: "/Other") == nil)
        index.replace(inFolders: ["/TV"], with: [])
        #expect(index.all.isEmpty)
    }
}

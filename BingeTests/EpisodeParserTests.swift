//
//  EpisodeParserTests.swift
//  BingeTests
//
//  The filename parser: show, season, episode and episode title from real-world
//  folder layouts and file names. To teach the parser a new naming style, add
//  the example here first.
//

import Testing
@testable import Binge

/// One path to parse and what should come out (nil = Unsorted).
struct ParserCase: Sendable, CustomTestStringConvertible {
    let path: String
    let libraryFolder: String
    let expected: ParsedEpisode?

    var testDescription: String { path }
}

private func episode(_ show: String, year: Int? = nil, _ season: Int, _ number: Int,
                     last: Int? = nil, title: String? = nil, extra: Bool = false) -> ParsedEpisode {
    ParsedEpisode(showTitle: show, showYear: year, season: season, episode: number,
                  lastEpisode: last, episodeTitle: title, isExtra: extra)
}

private func check(_ path: String, in library: String = "TV", _ expected: ParsedEpisode?) -> ParserCase {
    ParserCase(path: path, libraryFolder: library, expected: expected)
}

struct EpisodeParserTests {

    static let cases: [ParserCase] = [
        // The usual "Show/Season N/file" layout.
        check("The Office (US)/Season 2/The.Office.US.S02E03.720p.HDTV.x264-GRP.mkv",
              episode("The Office (US)", 2, 3)),
        check("Severance/Season 1/s01e01.mkv", episode("Severance", 1, 1)),
        check("Severance/S02/Severance - S02E03 - Who Is Alive.mkv",
              episode("Severance", 2, 3, title: "Who Is Alive")),
        check("The Bear/Season 3/The Bear S03E01 Tomorrow.mkv", episode("The Bear", 3, 1, title: "Tomorrow")),
        check("Show/Season 1/Show.S01E02.Eleven.mkv", episode("Show", 1, 2, title: "Eleven")),

        // 1x02 and "Season 1 / Episode 2".
        check("Doctor Who (2005)/Season 1/Doctor Who - 1x01 - Rose.avi",
              episode("Doctor Who", year: 2005, 1, 1, title: "Rose")),
        check("Sherlock/Series 2/Sherlock.2x01.A.Scandal.in.Belgravia.mkv",
              episode("Sherlock", 2, 1, title: "A Scandal in Belgravia")),
        check("Show/Season 1/Episode 2.mkv", episode("Show", 1, 2)),
        check("Chernobyl/Season 1/Episode 2.mp4", episode("Chernobyl", 1, 2)),
        check("Show.Season.2.Episode.5.mkv", episode("Show", 2, 5)),

        // Episode number only: season from the folder, or season 1.
        check("Chernobyl/Episode 3.mkv", episode("Chernobyl", 1, 3)),
        check("Chernobyl - Part 1.mkv", in: "Chernobyl", episode("Chernobyl", 1, 1)),
        check("Friends/Specials/E01.mkv", episode("Friends", 0, 1)),
        check("Show/Season 1/Disc 2/E04.mkv", episode("Show", 1, 4)),

        // Leading numbers count only inside a season folder.
        check("Fargo/Season 01/02 - The Rooster Prince.mkv", episode("Fargo", 1, 2, title: "The Rooster Prince")),
        check("Fargo/02 - The Rooster Prince.mkv", nil),

        // Specials are season 0.
        check("Friends/Specials/Friends - S00E01 - The One That Goes Behind the Scenes.mkv",
              episode("Friends", 0, 1, title: "The One That Goes Behind the Scenes")),

        // Double episodes.
        check("Lost.S01E01E02.Pilot.mkv", episode("Lost", 1, 1, last: 2, title: "Pilot")),
        check("Lost.S01E01-E02.mkv", episode("Lost", 1, 1, last: 2)),
        check("Lost - S01E01-02 - Pilot.mkv", episode("Lost", 1, 1, last: 2, title: "Pilot")),
        check("Show.S01E02-720p.mkv", episode("Show", 1, 2)),

        // Files loose in the library folder: show from the file name.
        check("Breaking.Bad.S05E14.Ozymandias.1080p.WEB-DL.mkv",
              episode("Breaking Bad", 5, 14, title: "Ozymandias")),
        check("Doctor.Who.2005.S02E04.mkv", episode("Doctor Who", year: 2005, 2, 4)),
        check("the.expanse.s3e7.mkv", episode("The Expanse", 3, 7)),
        check("[SubsPlease] Frieren - S01E05 (1080p).mkv", episode("Frieren", 1, 5)),
        check("The Office - S02E01 - The Dundies [1080p].mkv", episode("The Office", 2, 1, title: "The Dundies")),
        check("Show S01 E02.mkv", episode("Show", 1, 2)),
        check("Show.S01.E02.mkv", episode("Show", 1, 2)),

        // A library folder that is itself one show.
        check("S01E02.mkv", in: "Severance", episode("Severance", 1, 2)),
        check("Season 1/S01E03.mkv", in: "Severance", episode("Severance", 1, 3)),

        // Season packs, release folders and category folders.
        check("The Office Season 1/The.Office.S01E01.mkv", episode("The Office", 1, 1)),
        check("Comedy/The Office Season 1/Pilot S01E01.mkv", episode("The Office", 1, 1)),
        check("The Office (US)/The.Office.S03.1080p.BluRay/The.Office.S03E05.mkv", episode("The Office (US)", 3, 5)),
        check("Fargo.S02.1080p.BluRay.x264/Fargo.S02E01.Waiting.for.Dutch.mkv",
              episode("Fargo", 2, 1, title: "Waiting for Dutch")),
        check("Mr. Robot/Season 1/Mr.Robot.S01E01.720p/mr.robot.s01e01.720p.mkv", episode("Mr. Robot", 1, 1)),

        // Years, numbers in titles and big season numbers.
        check("1883 (2021)/Season 1/1883.S01E01.mkv", episode("1883", year: 2021, 1, 1)),
        check("The 100/Season 1/The.100.S01E01.mkv", episode("The 100", 1, 1)),
        check("Planet Earth II (2016)/Season 01/Planet Earth II (2016) - S01E01 - Islands.mkv",
              episode("Planet Earth II", year: 2016, 1, 1, title: "Islands")),
        check("Some Show/Season 2023/S2023E05.mkv", episode("Some Show", 2023, 5)),

        // Release tags are cut from titles.
        check("Ted Lasso/Season 3/Ted.Lasso.S03E12.So.Long.Farewell.2160p.ATVP.WEB-DL.DDP5.1.Atmos.DV.HDR.H.265-FLUX.mkv",
              episode("Ted Lasso", 3, 12, title: "So Long Farewell")),

        // Unsorted: nothing to go on.
        check("Planet Earth/Planet Earth 1920x1080.mkv", nil),
        check("Movies/Inception (2010).mkv", nil),
        check("Extras/Making Of.mkv", nil),

        // Extras folders: specials of the show they're in, numbered later.
        check("Show/Extras/Making Of.mkv", episode("Show", 0, 0, title: "Making Of", extra: true)),
        check("Fargo Season 2/Featurettes/Gag.Reel.1080p.mkv", episode("Fargo", 0, 0, title: "Gag Reel", extra: true)),
        check("Doctor Who (2005)/Extras/Doctor Who Extra - Pilot Commentary (Part 1).avi",
              episode("Doctor Who", year: 2005, 0, 0, title: "Pilot Commentary (Part 1)", extra: true)),
        check("Extras/Larry's Show Extra - Interviews - Part 2.avi", in: "Larry's Show",
              episode("Larry's Show", 0, 0, title: "Interviews - Part 2", extra: true)),
        // A full season and episode still wins, and so does the series called Extras.
        check("Show/Extras/Show S00E03 Bloopers.mkv", episode("Show", 0, 3, title: "Bloopers")),
        check("Extras/Season 1/Extras - Episode 2.mkv", episode("Extras", 1, 2)),
        check("Random clip.mkv", nil),
    ]

    @Test(arguments: cases)
    func parses(_ testCase: ParserCase) {
        let result = EpisodeParser.parse(testCase.path, libraryFolderName: testCase.libraryFolder)
        #expect(result == testCase.expected)
    }
}

struct FolderKindTests {
    @Test(arguments: [
        ("Season 1", EpisodeParser.FolderKind.season(1)),
        ("Season 01", .season(1)),
        ("season.2", .season(2)),
        ("Season1", .season(1)),
        ("S03", .season(3)),
        ("Series 4", .season(4)),
        ("Specials", .season(0)),
        ("Season 1 (2005)", .season(1)),
        ("Fargo Season 2", .seasonPack(show: "Fargo", season: 2)),
        ("The.Office.S01.1080p", .seasonPack(show: "The.Office", season: 1)),
        ("The.Office.S01E01.HDTV", .release(show: "The.Office.")),
        ("Extras", .ignored),
        ("Disc 2", .ignored),
        ("The Office", .plain),
        ("Superman & Lois", .plain),
        ("Severance", .plain),
    ])
    func classifies(_ name: String, _ expected: EpisodeParser.FolderKind) {
        #expect(EpisodeParser.classify(folder: name) == expected)
    }
}

struct ShowNameTests {
    @Test(arguments: [
        ("The.Office.US", "The Office US", nil as Int?),
        ("Mr. Robot", "Mr. Robot", nil),
        ("Doctor Who (2005)", "Doctor Who", 2005),
        ("Doctor.Who.2005.", "Doctor Who", 2005),
        ("1883", "1883", nil),
        ("1883 (2021)", "1883", 2021),
        ("the expanse", "The Expanse", nil),
        ("[Group] Frieren - ", "Frieren", nil),
        ("Show_Name", "Show Name", nil),
        ("The Office (US)", "The Office (US)", nil),
    ])
    func cleans(_ raw: String, _ title: String, _ year: Int?) {
        let cleaned = ShowName.clean(raw)
        #expect(cleaned.title == title)
        #expect(cleaned.year == year)
    }

    @Test func keysIgnorePunctuationAndCase() {
        #expect(ShowName.key(title: "The Office (US)", year: nil) == "the office us")
        #expect(ShowName.key(title: "Mr. Robot", year: nil) == ShowName.key(title: "Mr Robot", year: nil))
        #expect(ShowName.key(title: "Doctor Who", year: 2005) == "doctor who|2005")
        #expect(ShowName.key(title: "Law & Order", year: nil) == "law and order")
        #expect(ShowName.key(title: "Pokémon", year: nil) == "pokemon")
    }

    @Test func relatedNames() {
        #expect(ShowName.related("The Office (US)", "The.Office"))
        #expect(ShowName.related("Mr. Robot", "Mr.Robot"))
        #expect(!ShowName.related("Comedy", "The Office"))
        #expect(!ShowName.related("The Officer", "The Office"))
    }
}

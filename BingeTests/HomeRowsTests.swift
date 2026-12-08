//
//  HomeRowsTests.swift
//  BingeTests
//
//  What lands in Continue Watching and Next Up, what a show page's Play
//  button plays, and which episode autoplay picks next, on small made-up
//  shows in an in-memory library.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

@MainActor
@Suite(.serialized)
struct HomeRowsTests {
    private let container = LibraryDatabase.inMemory()
    private var context: ModelContext { container.mainContext }

    /// A show with `episodes[season]` episodes per season (0 = specials).
    private func makeShow(_ title: String, _ episodes: [Int: Int]) throws -> Show {
        let show = Show(key: title.lowercased(), title: title, year: nil)
        context.insert(show)
        for (season, count) in episodes {
            for number in 1...count {
                let path = "/Volumes/TV/\(title)/S\(season)E\(number).mkv"
                let episode = Episode(path: path, folderPath: "/Volumes/TV", fileSize: 1_000,
                                      modifiedAt: .now, fingerprint: nil)
                context.insert(episode)
                episode.show = show
                episode.season = season
                episode.number = number
            }
        }
        try context.save()
        return show
    }

    private func episode(_ show: Show, _ season: Int, _ number: Int) throws -> Episode {
        try #require(show.episodes.first { $0.season == season && $0.number == number })
    }

    /// A moment `minutes` minutes ago, so tests can order activity.
    private func ago(_ minutes: Double) -> Date { Date(timeIntervalSinceNow: -minutes * 60) }

    private func watch(_ episode: Episode, minutesAgo: Double = 60) {
        episode.isWatched = true
        episode.watchedAt = ago(minutesAgo)
        episode.lastPlayedAt = ago(minutesAgo)
        episode.positionMs = 0
        episode.durationMs = 2_700_000
    }

    private func stopPartway(_ episode: Episode, minutesAgo: Double = 30) {
        episode.positionMs = 600_000
        episode.durationMs = 2_700_000
        episode.lastPlayedAt = ago(minutesAgo)
    }

    private func titles(_ episodes: [Episode]) -> [String] {
        episodes.map { "\($0.show?.title ?? "?") \($0.seasonEpisodeLabel)" }
    }

    // MARK: Continue Watching

    @Test func continueWatchingIsWhatYoureInTheMiddleOfNewestFirst() throws {
        let office = try makeShow("Office", [1: 4])
        let lost = try makeShow("Lost", [1: 3])
        stopPartway(try episode(office, 1, 2), minutesAgo: 90)
        stopPartway(try episode(lost, 1, 1), minutesAgo: 5)
        watch(try episode(office, 1, 1))                  // finished: not in the row
        let gone = try episode(lost, 1, 3)
        stopPartway(gone, minutesAgo: 1)
        gone.isMissing = true                             // file gone: not in the row

        let row = HomeRows.continueWatching(from: office.episodes + lost.episodes)
        #expect(titles(row) == ["Lost S1E1", "Office S1E2"])
    }

    @Test func continueWatchingKeepsEpisodesWithAnUnknownLength() throws {
        let show = try makeShow("Odd", [1: 1])
        let episode = try episode(show, 1, 1)
        episode.positionMs = 90_000
        episode.lastPlayedAt = .now
        #expect(HomeRows.continueWatching(from: show.episodes).count == 1)
        #expect(episode.timeLeftText == "Partway through")
    }

    @Test func continueWatchingIsLimited() throws {
        let show = try makeShow("Long", [1: 8])
        for (index, episode) in show.episodes.enumerated() { stopPartway(episode, minutesAgo: Double(index)) }
        #expect(HomeRows.continueWatching(from: show.episodes, limit: 5).count == 5)
    }

    // MARK: Next Up

    @Test func nextUpIsTheEpisodeAfterTheFurthestWatched() throws {
        let show = try makeShow("Office", [1: 4, 2: 3])
        watch(try episode(show, 1, 1))
        watch(try episode(show, 1, 2))
        #expect(HomeRows.nextEpisode(in: show)?.seasonEpisodeLabel == "S1E3")

        watch(try episode(show, 1, 3))
        watch(try episode(show, 1, 4))
        #expect(HomeRows.nextEpisode(in: show)?.seasonEpisodeLabel == "S2E1", "Carries on into the next season")
    }

    @Test func rewatchingAnEarlyEpisodeDoesntSendYouBack() throws {
        let show = try makeShow("Office", [1: 6])
        for number in 1...4 { watch(try episode(show, 1, number), minutesAgo: 100 - Double(number)) }
        watch(try episode(show, 1, 1), minutesAgo: 1)    // watched again just now
        #expect(HomeRows.nextEpisode(in: show)?.seasonEpisodeLabel == "S1E5")
    }

    @Test func gapsBeforeTheFurthestWatchedAreIgnored() throws {
        let show = try makeShow("Fargo", [1: 5])
        watch(try episode(show, 1, 3))                    // started at episode 3
        #expect(HomeRows.nextEpisode(in: show)?.seasonEpisodeLabel == "S1E4")
    }

    @Test func showsWithNothingNextAreLeftOut() throws {
        let unstarted = try makeShow("Unstarted", [1: 3])

        let caughtUp = try makeShow("Caught Up", [1: 2])
        watch(try episode(caughtUp, 1, 1))
        watch(try episode(caughtUp, 1, 2))

        let midEpisode = try makeShow("Mid Episode", [1: 3])
        watch(try episode(midEpisode, 1, 1))
        stopPartway(try episode(midEpisode, 1, 2))      // in Continue Watching instead

        #expect(HomeRows.nextEpisode(in: unstarted) == nil)
        #expect(HomeRows.nextEpisode(in: caughtUp) == nil)
        #expect(HomeRows.nextEpisode(in: midEpisode) == nil)
        #expect(HomeRows.nextUp(from: [unstarted, caughtUp, midEpisode]).isEmpty)
    }

    @Test func specialsDontCount() throws {
        let show = try makeShow("Severance", [0: 2, 1: 3])
        watch(try episode(show, 0, 1))
        #expect(HomeRows.nextEpisode(in: show) == nil, "Watching a special doesn't start the show")

        watch(try episode(show, 1, 3))
        #expect(HomeRows.nextEpisode(in: show) == nil, "Caught up; the unwatched special isn't next")
    }

    @Test func missingFilesAreSkipped() throws {
        let show = try makeShow("Lost", [1: 4])
        watch(try episode(show, 1, 1))
        try episode(show, 1, 2).isMissing = true
        #expect(HomeRows.nextEpisode(in: show)?.seasonEpisodeLabel == "S1E3")
    }

    @Test func nextUpPutsTheShowYouTouchedLastFirst() throws {
        let office = try makeShow("Office", [1: 3])
        let lost = try makeShow("Lost", [1: 3])
        let fargo = try makeShow("Fargo", [1: 3])
        watch(try episode(office, 1, 1), minutesAgo: 300)
        watch(try episode(lost, 1, 1), minutesAgo: 10)
        watch(try episode(fargo, 1, 1), minutesAgo: 200)
        // Marking an episode by hand counts as activity too.
        try episode(fargo, 1, 3).watchedAt = ago(2)
        try episode(fargo, 1, 3).isWatched = true

        #expect(titles(HomeRows.nextUp(from: [office, lost, fargo])) == ["Lost S1E2", "Office S1E2"],
                "Fargo is caught up (E3 watched), so it drops out")

        try episode(fargo, 1, 3).isWatched = false
        #expect(titles(HomeRows.nextUp(from: [office, lost, fargo])) == ["Fargo S1E2", "Lost S1E2", "Office S1E2"])
    }

    // MARK: The episode after this one (autoplay, Next Episode)

    @Test func theNextEpisodeCarriesOnIntoTheNextSeason() throws {
        let show = try makeShow("Office", [1: 2, 2: 2])
        #expect(HomeRows.episode(after: try episode(show, 1, 1))?.seasonEpisodeLabel == "S1E2")
        #expect(HomeRows.episode(after: try episode(show, 1, 2))?.seasonEpisodeLabel == "S2E1")
        #expect(HomeRows.episode(after: try episode(show, 2, 2)) == nil, "Nothing after the last episode")
    }

    @Test func specialsAndRegularEpisodesDontMix() throws {
        let show = try makeShow("Severance", [0: 2, 1: 2])
        #expect(HomeRows.episode(after: try episode(show, 0, 1))?.seasonEpisodeLabel == "Special 2")
        #expect(HomeRows.episode(after: try episode(show, 0, 2)) == nil, "The last special doesn't roll into season 1")
        #expect(HomeRows.episode(after: try episode(show, 1, 2)) == nil, "The last episode doesn't roll into the specials")
    }

    @Test func autoplaySkipsMissingFilesButNotWatchedOnes() throws {
        let show = try makeShow("Lost", [1: 4])
        try episode(show, 1, 2).isMissing = true
        watch(try episode(show, 1, 3))
        #expect(HomeRows.episode(after: try episode(show, 1, 1))?.seasonEpisodeLabel == "S1E3",
                "Plays straight on, like a TV box set")
    }

    @Test func thePreviousEpisodeGoesBackIntoTheLastSeason() throws {
        let show = try makeShow("Office", [0: 2, 1: 2, 2: 2])
        #expect(HomeRows.episode(before: try episode(show, 2, 1))?.seasonEpisodeLabel == "S1E2")
        #expect(HomeRows.episode(before: try episode(show, 1, 2))?.seasonEpisodeLabel == "S1E1")
        #expect(HomeRows.episode(before: try episode(show, 1, 1)) == nil, "Nothing before the first episode, not even specials")
        #expect(HomeRows.episode(before: try episode(show, 0, 2))?.seasonEpisodeLabel == "Special 1")
        #expect(HomeRows.episode(before: try episode(show, 0, 1)) == nil)
    }

    // MARK: A show's Play button

    @Test func playButtonPrefersResumeThenNextThenTheStart() throws {
        let show = try makeShow("Office", [0: 1, 1: 4])
        #expect(HomeRows.playTarget(in: show)?.seasonEpisodeLabel == "S1E1", "Never watched: the first episode, not a special")

        watch(try episode(show, 1, 1))
        #expect(HomeRows.playTarget(in: show)?.seasonEpisodeLabel == "S1E2")

        stopPartway(try episode(show, 1, 3))
        #expect(HomeRows.playTarget(in: show)?.seasonEpisodeLabel == "S1E3", "Resume beats next up")

        try episode(show, 1, 3).positionMs = 0
        for number in 2...4 { watch(try episode(show, 1, number)) }
        #expect(HomeRows.playTarget(in: show)?.seasonEpisodeLabel == "S1E1", "All watched: from the top")
    }
}

//
//  WatchProgressTests.swift
//  BingeTests
//
//  Saving progress from the player's snapshots into an in-memory library:
//  positions are saved (and really written), episodes get marked watched,
//  rewatching keeps the mark, files that never started change nothing, and
//  Mark as Watched / Unwatched works for one episode or a season.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

@MainActor
@Suite(.serialized)
struct WatchProgressTests {
    private let length = 45 * 60_000

    private func make(rules: ProgressRules = .standard) -> (WatchProgress, Library, ErrorCenter) {
        let errors = ErrorCenter(writesLog: false)
        let library = Library(container: LibraryDatabase.inMemory(), errors: errors)
        return (WatchProgress(library: library, errors: errors, rules: { rules }), library, errors)
    }

    @discardableResult
    private func addEpisode(_ library: Library, _ fileName: String = "Show.S01E01.mkv") -> Episode {
        let episode = Episode(path: "/Volumes/TV/Show/Season 1/\(fileName)", folderPath: "/Volumes/TV",
                              fileSize: 1_000, modifiedAt: .now, fingerprint: nil)
        library.context.insert(episode)
        return episode
    }

    private func snapshot(_ episode: Episode, at positionMs: Int, of durationMs: Int? = nil,
                          _ reason: PlaybackSnapshot.Reason = .periodic,
                          didStart: Bool = true, reachedEnd: Bool = false) -> PlaybackSnapshot {
        PlaybackSnapshot(url: episode.url, reason: reason, positionMs: positionMs,
                         durationMs: durationMs ?? length, didStart: didStart, reachedEnd: reachedEnd)
    }

    // MARK: Saving

    @Test func savesThePositionAndLength() throws {
        let (watch, library, errors) = make()
        let episode = addEpisode(library)

        watch.record(snapshot(episode, at: 12 * 60_000))

        #expect(episode.positionMs == 12 * 60_000)
        #expect(episode.durationMs == length)
        #expect(!episode.isWatched)
        #expect(episode.lastPlayedAt != nil)
        #expect(episode.isInProgress)
        #expect(episode.timeLeftText == "33 min left")
        #expect(errors.current == nil)

        // Really saved: a separate context reading the same store sees it.
        let fresh = try ModelContext(library.container).fetch(FetchDescriptor<Episode>())
        #expect(fresh.first?.positionMs == 12 * 60_000)
    }

    @Test func aFileClosedBeforeItStartedChangesNothing() {
        let (watch, library, _) = make()
        let episode = addEpisode(library)
        watch.record(snapshot(episode, at: 20 * 60_000))

        // Reopened to resume, then closed while still opening.
        watch.record(snapshot(episode, at: 20 * 60_000, of: 0, .closed, didStart: false))
        #expect(episode.positionMs == 20 * 60_000)
        #expect(episode.durationMs == length)
    }

    @Test func passingTheThresholdMarksItWatched() {
        let (watch, library, _) = make()
        let episode = addEpisode(library)

        watch.record(snapshot(episode, at: 42 * 60_000))

        #expect(episode.isWatched)
        #expect(episode.watchedAt != nil)
        #expect(episode.positionMs == 0, "Watched episodes start from the beginning")
        #expect(!episode.isInProgress)
    }

    @Test func playingToTheEndCountsEvenWithoutALength() {
        let (watch, library, _) = make()
        let episode = addEpisode(library)

        watch.record(snapshot(episode, at: 0, of: 0, .ended, reachedEnd: true))
        #expect(episode.isWatched)
    }

    @Test func rewatchingKeepsTheMarkAndSavesThePosition() throws {
        let (watch, library, _) = make()
        let episode = addEpisode(library)
        watch.record(snapshot(episode, at: 44 * 60_000, .ended, reachedEnd: true))
        let firstWatched = try #require(episode.watchedAt)

        watch.record(snapshot(episode, at: 20 * 60_000, .paused))

        #expect(episode.isWatched)
        #expect(episode.watchedAt == firstWatched)
        #expect(episode.positionMs == 20 * 60_000)
    }

    @Test func filesOutsideTheLibraryAreIgnored() {
        let (watch, library, errors) = make()
        let episode = addEpisode(library)
        let stranger = PlaybackSnapshot(url: URL(fileURLWithPath: "/Users/me/Downloads/clip.mp4"), reason: .closed,
                                        positionMs: 60_000, durationMs: 120_000, didStart: true, reachedEnd: false)
        watch.record(stranger)
        #expect(episode.positionMs == 0)
        #expect(episode.lastPlayedAt == nil)
        #expect(errors.current == nil)
    }

    @Test func theSettingIsReadEachTime() {
        final class Box { var rules = ProgressRules.standard }
        let box = Box()
        let errors = ErrorCenter(writesLog: false)
        let library = Library(container: LibraryDatabase.inMemory(), errors: errors)
        let watch = WatchProgress(library: library, errors: errors, rules: { box.rules })
        let episode = addEpisode(library)

        watch.record(snapshot(episode, at: 37 * 60_000))
        #expect(!episode.isWatched, "82 % isn't watched by the standard rules")

        box.rules = ProgressRules(watchedPercent: 80, watchedMinutesLeft: 2)
        watch.record(snapshot(episode, at: 37 * 60_000))
        #expect(episode.isWatched)
    }

    // MARK: Resuming

    @Test func resumesFromTheSavedPosition() {
        let (watch, library, _) = make()
        let episode = addEpisode(library)
        #expect(watch.startPoint(for: episode) == 0, "Never played")

        watch.record(snapshot(episode, at: 12 * 60_000))
        #expect(watch.startPoint(for: episode) == 12 * 60_000)
        #expect(watch.startPoint(for: episode, fromStart: true) == 0)

        watch.record(snapshot(episode, at: 5_000, .closed))
        #expect(watch.startPoint(for: episode) == 0, "Stopped in the first few seconds")
    }

    // MARK: Marking by hand

    // MARK: Audio and subtitle tracks

    @Test func trackChoicesAreRememberedForTheWholeShow() {
        let (watch, library, _) = make()
        let first = addEpisode(library, "Show.S01E01.mkv")
        let second = addEpisode(library, "Show.S01E02.mkv")
        let show = Show(key: "show", title: "Show", year: nil)
        library.context.insert(show)
        first.show = show
        second.show = show
        #expect(watch.trackPreference(for: second) == nil, "Nothing picked yet: VLC's defaults")

        watch.rememberTracks(TrackPreference(audio: "Commentary - [English]"), for: first.url)
        watch.rememberTracks(TrackPreference(subtitle: TrackPreference.subtitlesOff), for: first.url)
        #expect(watch.trackPreference(for: second)
                == TrackPreference(audio: "Commentary - [English]", subtitle: TrackPreference.subtitlesOff),
                "Picking subtitles keeps the audio choice, and the other way round")
    }

    @Test func trackChoicesOutsideTheLibraryAreIgnored() {
        let (watch, _, _) = make()
        watch.rememberTracks(TrackPreference(audio: "Track 2"), for: URL(filePath: "/Users/me/Downloads/clip.mkv"))
        #expect(watch.episode(playing: URL(filePath: "/Users/me/Downloads/clip.mkv")) == nil)
    }

    @Test func markOneEpisodeWatchedAndUnwatched() {
        let (watch, library, _) = make()
        let episode = addEpisode(library)
        watch.record(snapshot(episode, at: 12 * 60_000))

        watch.setWatched(true, for: [episode])
        #expect(episode.isWatched)
        #expect(episode.watchedAt != nil)
        #expect(episode.positionMs == 0)

        watch.setWatched(false, for: [episode])
        #expect(!episode.isWatched)
        #expect(episode.watchedAt == nil)
        #expect(episode.positionMs == 0)
    }

    @Test func removingFromContinueWatchingOnlyForgetsThatPlace() throws {
        let (watch, library, _) = make()
        let first = addEpisode(library, "Show.S01E01.mkv")
        let second = addEpisode(library, "Show.S01E02.mkv")
        watch.record(snapshot(first, at: 12 * 60_000))
        watch.record(snapshot(second, at: 20 * 60_000))
        first.isWatched = true   // seen before, partway through again
        #expect(HomeRows.continueWatching(from: [first, second]).count == 2)

        watch.removeFromContinueWatching(first)
        #expect(HomeRows.continueWatching(from: [first, second]).map(\.path) == [second.path])
        #expect(first.isWatched, "Still counts as watched")
        #expect(watch.startPoint(for: first) == 0)
        #expect(second.positionMs > 0)

        let saved = try ModelContext(library.container).fetch(FetchDescriptor<Episode>())
        #expect(saved.filter { $0.positionMs > 0 }.count == 1)
    }

    @Test func markAWholeSeason() throws {
        let (watch, library, _) = make()
        let season = (1...4).map { addEpisode(library, "Show.S01E0\($0).mkv") }
        watch.record(snapshot(season[1], at: 10 * 60_000))
        watch.record(snapshot(season[2], at: 44 * 60_000))

        watch.setWatched(true, for: season)
        #expect(season.allSatisfy { $0.isWatched && $0.positionMs == 0 })

        watch.setWatched(false, for: season)
        #expect(season.allSatisfy { !$0.isWatched && $0.watchedAt == nil && $0.positionMs == 0 })

        let fresh = try ModelContext(library.container).fetch(FetchDescriptor<Episode>())
        #expect(fresh.count == 4)
        #expect(fresh.allSatisfy { !$0.isWatched })
    }
}

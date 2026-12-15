//
//  NowPlayingTests.swift
//  BingeTests
//
//  When Binge tells the system's Now Playing panel something new, and what
//  the panel shows with nothing loaded. The buttons themselves are checked
//  against real playback in PlayerPlaybackTests.
//

import Foundation
import Testing
@testable import Binge

@MainActor
struct NowPlayingTests {

    private let playing = NowPlayingInfo(title: "The Office · S2E3 · Diversity Day", elapsedSeconds: 100,
                                         durationSeconds: 1_320, isPlaying: true, clockRunning: true)

    @Test func nothingLoadedShowsNothingAndTurnsButtonsDown() {
        let player = PlayerController(errors: ErrorCenter(writesLog: false))
        #expect(NowPlaying.info(for: player) == nil)
        let nowPlaying = NowPlaying(player: player)
        for command: NowPlayingCommand in [.play, .pause, .togglePlayPause, .skipForward, .skipBackward,
                                           .seek(toSeconds: 5)] {
            #expect(!nowPlaying.handle(command), "\(command) should be passed on")
        }
    }

    @Test func loadingAndUnloadingAreNews() {
        #expect(NowPlaying.needsPublish(old: nil, new: playing, secondsSince: 0))
        #expect(NowPlaying.needsPublish(old: playing, new: nil, secondsSince: 0))
        #expect(!NowPlaying.needsPublish(old: nil, new: nil, secondsSince: 0))
    }

    @Test func theClockTickingIsNotNews() {
        var later = playing
        later.elapsedSeconds = 105
        #expect(!NowPlaying.needsPublish(old: playing, new: later, secondsSince: 5))
    }

    @Test func aSeekIsNews() {
        var later = playing
        later.elapsedSeconds = 400
        #expect(NowPlaying.needsPublish(old: playing, new: later, secondsSince: 5))
        // Paused, the shown position doesn't move, so any jump counts.
        var paused = playing
        paused.isPlaying = false
        paused.clockRunning = false
        var moved = paused
        moved.elapsedSeconds = 110
        #expect(NowPlaying.needsPublish(old: paused, new: moved, secondsSince: 5))
    }

    @Test func pausingTitleAndLengthAreNews() {
        var paused = playing
        paused.isPlaying = false
        paused.clockRunning = false
        #expect(NowPlaying.needsPublish(old: playing, new: paused, secondsSince: 0))
        var other = playing
        other.title = "The Office · S2E4 · Halloween"
        #expect(NowPlaying.needsPublish(old: playing, new: other, secondsSince: 0))
        var longer = playing
        longer.durationSeconds = 1_400
        #expect(NowPlaying.needsPublish(old: playing, new: longer, secondsSince: 0))
    }
}

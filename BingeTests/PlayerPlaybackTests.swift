//
//  PlayerPlaybackTests.swift
//  BingeTests
//
//  End-to-end checks that VLCKit really plays files through PlayerController:
//  a small MKV starts, its clock advances, seeking works, and a corrupt file
//  produces BG-103. Fixtures live in BingeTests/Fixtures (made with ffmpeg).
//

import AppKit
import Foundation
import Testing
@testable import Binge

private final class BundleToken {}

@MainActor
@Suite(.serialized)
struct PlayerPlaybackTests {

    private func fixture(_ name: String) throws -> URL {
        let url = Bundle(for: BundleToken.self).url(forResource: name, withExtension: nil)
        return try #require(url, "Missing test fixture \(name)")
    }

    /// Puts the player's video view in an off-screen window, as the app does
    /// on screen, so VLC has somewhere to draw.
    private func makePlayer() -> (PlayerController, ErrorCenter, NSWindow) {
        let errors = ErrorCenter(writesLog: false)
        let player = PlayerController(errors: errors)
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 320, height: 180),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        player.videoView.frame = window.contentView?.bounds ?? .zero
        window.contentView?.addSubview(player.videoView)
        window.orderBack(nil)
        player.toggleMute()   // silent tests; mute isn't saved, unlike volume
        return (player, errors, window)
    }

    /// Waits up to `timeout` for a condition, letting VLC's callbacks run.
    private func waitUntil(timeout: Duration = .seconds(10), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    @Test func playsAnMKVAndTheClockAdvances() async throws {
        let (player, errors, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"))
        #expect(player.status == .opening)

        let started = await waitUntil { player.status == .playing && player.timeMs > 300 }
        #expect(started, "Never reached playing; status \(player.status), time \(player.timeMs)")
        #expect(errors.current == nil)
        #expect((3_900...4_200).contains(player.lengthMs), "Length was \(player.lengthMs) ms")
    }

    @Test func goingBackWhilePlayingCarriesOnInTheCorner() async throws {
        let (player, errors, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"))
        #expect(await waitUntil { player.status == .playing && player.timeMs > 300 })
        player.leaveForLibrary()
        #expect(player.isMinimized && player.hasMedia)

        // The video moves to another place in the window, as it does on screen.
        let corner = NSView(frame: NSRect(x: 0, y: 0, width: 160, height: 90))
        window.contentView?.addSubview(corner)
        player.videoView.frame = corner.bounds
        corner.addSubview(player.videoView)
        let before = player.timeMs
        #expect(await waitUntil { player.status == .playing && player.timeMs > before + 500 })
        #expect(errors.current == nil)

        // Paused, there's nothing to carry on.
        player.isMinimized = false
        player.togglePlayPause()
        #expect(await waitUntil { player.status == .paused })
        player.leaveForLibrary()
        #expect(!player.hasMedia && !player.isMinimized)
    }

    @Test func openingAFileStartsFullSize() throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }
        player.open(try fixture("sample-4s.mkv"))
        player.leaveForLibrary()
        #expect(player.isMinimized)
        player.open(try fixture("sample-4s.mkv"))
        #expect(!player.isMinimized)
    }

    @Test func seekingMovesThePlayhead() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"))
        #expect(await waitUntil { player.status == .playing && player.lengthMs > 0 })

        player.togglePlayPause()
        #expect(await waitUntil { player.status == .paused })

        player.seek(toMs: 2_500)
        #expect(player.timeMs == 2_500)
        player.togglePlayPause()
        #expect(await waitUntil { player.status == .playing && player.timeMs >= 2_500 })
    }

    @Test func quickSkipsAddUp() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"))
        #expect(await waitUntil { player.status == .playing && player.lengthMs > 0 && player.timeMs > 100 })

        // Two presses of → in quick succession, as when tapping the key.
        let start = player.timeMs
        player.skip(seconds: 1)
        try await Task.sleep(for: .milliseconds(120))
        player.skip(seconds: 1)
        try await Task.sleep(for: .milliseconds(400))
        #expect(player.timeMs >= start + 2_000, "Started at \(start) ms, ended at \(player.timeMs) ms")
    }

    @Test func playsToTheEnd() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"))
        #expect(await waitUntil { player.status == .playing && player.lengthMs > 0 })
        player.seek(toMs: 3_000)   // 1 s before the end
        #expect(await waitUntil(timeout: .seconds(8)) { player.status == .ended })
        #expect(player.timeMs == player.lengthMs)
    }

    // MARK: Resuming and progress snapshots (milestone 3)

    @Test func resumesPartWayThrough() async throws {
        let (player, errors, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"), startAtMs: 2_000)
        #expect(player.timeMs == 2_000, "The bar shows the resume point straight away")
        #expect(player.resumedFromMs == 2_000)

        // Once playing, the clock never shows the start of the file.
        var earliest = Int.max
        let started = await waitUntil {
            if player.status == .playing { earliest = min(earliest, player.timeMs) }
            return player.status == .playing && player.timeMs > 2_300
        }
        #expect(started, "Never played; status \(player.status), time \(player.timeMs)")
        #expect(earliest >= 1_500, "Played from \(earliest) ms instead of 2000")
        #expect(errors.current == nil)
    }

    @Test func startOverGoesBackToTheBeginning() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"), startAtMs: 2_000)
        #expect(await waitUntil { player.status == .playing && player.timeMs >= 2_000 })

        player.startOver()
        #expect(player.resumedFromMs == nil)
        #expect(await waitUntil { player.status == .playing && player.timeMs > 0 && player.timeMs < 1_500 })
    }

    @Test func sendsSnapshotsForProgress() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }
        var snapshots: [PlaybackSnapshot] = []
        player.onPlayback = { snapshots.append($0) }
        player.progressInterval = .milliseconds(400)
        let url = try fixture("sample-4s.mkv")

        player.open(url)
        #expect(await waitUntil { snapshots.contains { $0.reason == .periodic } }, "No periodic snapshot while playing")

        player.togglePlayPause()
        let paused = try #require(snapshots.last)
        #expect(paused.reason == .paused)
        #expect(paused.url == url)
        #expect(paused.didStart)
        #expect(paused.positionMs > 0)
        #expect((3_900...4_200).contains(paused.durationMs))

        player.close()
        #expect(snapshots.last?.reason == .closed)
        let closed = try #require(snapshots.last)
        #expect(abs(closed.positionMs - paused.positionMs) < 500, "Paused at \(paused.positionMs), closed at \(closed.positionMs)")
    }

    @Test func endingSendsAnEndedSnapshot() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }
        var snapshots: [PlaybackSnapshot] = []
        player.onPlayback = { snapshots.append($0) }

        player.open(try fixture("sample-4s.mkv"), startAtMs: 2_500)
        #expect(await waitUntil(timeout: .seconds(8)) { player.status == .ended })
        let ended = try #require(snapshots.last)
        #expect(ended.reason == .ended)
        #expect(ended.reachedEnd)
        #expect(ended.positionMs == ended.durationMs)
    }

    @Test func closingWhileOpeningIsMarkedNotStarted() throws {
        let (player, _, window) = makePlayer()
        defer { window.close() }
        var snapshots: [PlaybackSnapshot] = []
        player.onPlayback = { snapshots.append($0) }

        player.open(try fixture("sample-4s.mkv"), startAtMs: 2_000)
        player.close()
        #expect(snapshots.count == 1)
        #expect(snapshots.first?.reason == .closed)
        #expect(snapshots.first?.didStart == false, "WatchProgress ignores it, so the saved position is kept")
    }

    // MARK: Audio and subtitle tracks
    // tracks-4s.mkv has two audio tracks (English; French titled
    // "Commentary") and two subtitle tracks (English, French).

    private func openTracksFile(_ player: PlayerController, tracks: TrackPreference? = nil) async throws {
        player.open(try fixture("tracks-4s.mkv"), tracks: tracks)
        let listed = await waitUntil {
            player.status == .playing && player.audioTracks.count == 2 && player.subtitleTracks.count == 2
        }
        #expect(listed, "Tracks: \(player.audioTracks.map(\.name)) / \(player.subtitleTracks.map(\.name))")
    }

    @Test func listsAndSwitchesTracks() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }
        var choices: [TrackPreference] = []
        player.onTrackChoice = { _, choice in choices.append(choice) }

        try await openTracksFile(player)
        print("VLC's track names:", player.audioTracks.map(\.name), player.subtitleTracks.map(\.name))

        let commentary = try #require(player.audioTracks.first { TrackMatcher.parts(of: $0.name).title == "commentary" })
        player.selectAudioTrack(commentary)
        #expect(player.currentAudioTrackID == commentary.id)

        let french = try #require(player.subtitleTracks.last)
        player.selectSubtitle(french)
        #expect(player.currentSubtitleID == french.id)
        player.selectSubtitle(nil)
        #expect(player.currentSubtitleID < 0)

        #expect(choices == [TrackPreference(audio: commentary.name),
                            TrackPreference(subtitle: french.name),
                            TrackPreference(subtitle: TrackPreference.subtitlesOff)])
    }

    @Test func picksTheShowsRememberedTracksWhenAFileStarts() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }

        try await openTracksFile(player)
        let audio = try #require(player.audioTracks.last)
        let subtitle = try #require(player.subtitleTracks.last)
        #expect(player.currentAudioTrackID != audio.id, "VLC starts on the first audio track")

        try await openTracksFile(player, tracks: TrackPreference(audio: audio.name, subtitle: subtitle.name))
        #expect(await waitUntil { player.currentAudioTrackID == audio.id && player.currentSubtitleID == subtitle.id },
                "Audio \(player.currentAudioTrackID), subtitles \(player.currentSubtitleID)")

        try await openTracksFile(player, tracks: TrackPreference(subtitle: TrackPreference.subtitlesOff))
        #expect(await waitUntil { player.currentSubtitleID < 0 }, "Subtitles \(player.currentSubtitleID)")
    }

    /// The system's play/pause key, headphone buttons and Control Center
    /// (NowPlaying) drive the player like Binge's own controls.
    @Test func systemPlayPauseButtonsDriveThePlayer() async throws {
        let (player, errors, window) = makePlayer()
        defer { player.close(); window.close() }
        let nowPlaying = NowPlaying(player: player)   // not started: no real system keys

        #expect(!nowPlaying.handle(.togglePlayPause), "Nothing loaded: the key goes to another app")

        player.open(try fixture("sample-4s.mkv"))
        #expect(await waitUntil { player.status == .playing && player.timeMs > 300 })
        #expect(NowPlaying.info(for: player)?.isPlaying == true)

        #expect(nowPlaying.handle(.pause))
        #expect(await waitUntil { player.status == .paused })
        #expect(NowPlaying.info(for: player)?.clockRunning == false)
        nowPlaying.handle(.pause)   // pausing twice stays paused
        try await Task.sleep(for: .milliseconds(300))
        #expect(player.status == .paused)

        #expect(nowPlaying.handle(.play))
        #expect(await waitUntil { player.status == .playing })
        nowPlaying.handle(.play)    // playing twice keeps playing
        try await Task.sleep(for: .milliseconds(300))
        #expect(player.status == .playing)

        nowPlaying.handle(.togglePlayPause)
        #expect(await waitUntil { player.status == .paused })
        nowPlaying.handle(.togglePlayPause)
        #expect(await waitUntil { player.status == .playing })

        nowPlaying.handle(.seek(toSeconds: 1))
        #expect(abs(player.timeMs - 1_000) < 500, "Seeked to \(player.timeMs) ms")
        #expect(errors.current == nil)
    }

    @Test func corruptFileReportsBG103() async throws {
        let (player, errors, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("corrupt.mkv"))
        let reported = await waitUntil { errors.current != nil }
        #expect(reported, "No error reported; status \(player.status)")
        #expect(errors.current?.code == .cannotOpen)
        #expect(player.status == .failed)
    }
}

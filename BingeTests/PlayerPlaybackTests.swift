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

    @Test func playsToTheEnd() async throws {
        let (player, _, window) = makePlayer()
        defer { player.close(); window.close() }

        player.open(try fixture("sample-4s.mkv"))
        #expect(await waitUntil { player.status == .playing && player.lengthMs > 0 })
        player.seek(toMs: 3_000)   // 1 s before the end
        #expect(await waitUntil(timeout: .seconds(8)) { player.status == .ended })
        #expect(player.timeMs == player.lengthMs)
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

//
//  FrameGrabberTests.swift
//  BingeTests
//
//  Grabbing frames with the real VLC thumbnailer, from the test fixtures
//  (BingeTests/Fixtures, made with ffmpeg).
//

import Foundation
import Testing
@testable import Binge

private final class FixtureBundleToken {}

@MainActor
@Suite(.serialized)
struct FrameGrabberTests {

    private func fixture(_ name: String) throws -> URL {
        let url = Bundle(for: FixtureBundleToken.self).url(forResource: name, withExtension: nil)
        return try #require(url, "Missing test fixture \(name)")
    }

    @Test func grabsAFrameFromAVideoFile() async throws {
        let data = try #require(await FrameGrabber().grab(try fixture("sample-4s.mkv"), at: 0.5))
        let size = try #require(ImageData.pixelSize(data))
        #expect(size.width > 0 && size.width <= 640)
        #expect(abs(Double(size.width) / Double(size.height) - 16.0 / 9.0) < 0.05)
    }

    @Test func grabsWaitTheirTurn() async throws {
        let grabber = FrameGrabber()
        let url = try fixture("sample-4s.mkv")
        async let first = grabber.grab(url, at: 0.2)
        async let second = grabber.grab(url, at: 0.8)
        let both = await [first, second]
        #expect(both.allSatisfy { $0 != nil })
    }

    @Test func aFileThatIsntThereGivesNothing() async {
        let missing = URL(fileURLWithPath: "/Volumes/No Such NAS/TV/Show/S01E01.mkv")
        #expect(await FrameGrabber().grab(missing, at: 0.2) == nil)
    }

    @Test func aBrokenFileGivesNothingAndDoesntBlockTheNext() async throws {
        let grabber = FrameGrabber()
        grabber.timeout = .seconds(8)
        #expect(await grabber.grab(try fixture("corrupt.mkv"), at: 0.2) == nil)
        #expect(await grabber.grab(try fixture("sample-4s.mkv"), at: 0.5) != nil)
    }
}

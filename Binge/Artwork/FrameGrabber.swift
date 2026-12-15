//
//  FrameGrabber.swift
//  Binge
//
//  Grabs a frame from a video file with VLC's thumbnailer: the stand-in
//  artwork when there's no TMDB key, TMDB doesn't know the show, or it's
//  offline. One grab runs at a time (each one briefly plays the file
//  silently in the background), and files that aren't there, such as on a
//  NAS that's off, are skipped without asking VLC. A grab VLC never
//  answers gives up after `timeout`, so one bad file can't hold up the rest.
//

import Foundation
#if os(macOS)
import VLCKit
#else
import MobileVLCKit
#endif

/// Something that can grab a frame as a JPEG. Tests use a fake.
@MainActor
protocol FrameGrabbing: AnyObject {
    /// A JPEG of the frame `position` (0…1) of the way through, or nil.
    /// `isWanted` is asked when its turn comes: false (the card has scrolled
    /// away) skips it.
    func grab(_ url: URL, at position: Float, isWanted: () -> Bool) async -> Data?
}

@MainActor
final class FrameGrabber: NSObject, FrameGrabbing {
    /// Frames come out 640 × 360 for 16:9 video (VLC keeps the aspect ratio).
    static let width: CGFloat = 640
    static let height: CGFloat = 360
    /// The longest one grab may take.
    var timeout: Duration = .seconds(20)

    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var current: (thumbnailer: VLCMediaThumbnailer, done: CheckedContinuation<Data?, Never>)?

    func grab(_ url: URL, at position: Float, isWanted: () -> Bool = { true }) async -> Data? {
        await takeTurn()
        defer { endTurn() }
        guard isWanted() else { return nil }

        // A stat on a NAS can hang for a while, so not on the main thread.
        let path = url.path(percentEncoded: false)
        let readable = await Task.detached { FileManager.default.isReadableFile(atPath: path) }.value
        guard readable else { return nil }

        return await withCheckedContinuation { continuation in
            let media = VLCMedia(url: url)
            media.addOption(":no-audio")   // never make a sound
            media.addOption(":no-spu")     // no subtitles burned into the frame
            let thumbnailer = VLCMediaThumbnailer(media: media, delegate: self, andVLCLibrary: nil)
            thumbnailer.thumbnailWidth = Self.width
            thumbnailer.thumbnailHeight = Self.height
            thumbnailer.snapshotPosition = min(max(position, 0.01), 0.95)
            current = (thumbnailer, continuation)
            thumbnailer.fetchThumbnail()
            let id = ObjectIdentifier(thumbnailer)
            Task { [timeout] in
                try? await Task.sleep(for: timeout)
                self.finish(nil, from: id)
            }
        }
    }

    /// Ends the grab in progress, if `thumbnailer` is the one doing it (a
    /// late answer from a grab that timed out is ignored).
    fileprivate func finish(_ data: Data?, from thumbnailer: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current.thumbnailer) == thumbnailer else { return }
        self.current = nil
        current.done.resume(returning: data)
    }

    // MARK: One at a time

    private func takeTurn() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func endTurn() {
        if waiting.isEmpty {
            busy = false
        } else {
            waiting.removeFirst().resume()   // stays busy for the next one
        }
    }
}

extension FrameGrabber: VLCMediaThumbnailerDelegate {
    nonisolated func mediaThumbnailer(_ mediaThumbnailer: VLCMediaThumbnailer, didFinishThumbnail thumbnail: CGImage) {
        // Encode here: a CGImage can't cross to the main actor, but Data can.
        let data = ImageData.jpeg(thumbnail)
        let id = ObjectIdentifier(mediaThumbnailer)
        Task { @MainActor in self.finish(data, from: id) }
    }

    nonisolated func mediaThumbnailerDidTimeOut(_ mediaThumbnailer: VLCMediaThumbnailer) {
        let id = ObjectIdentifier(mediaThumbnailer)
        Task { @MainActor in self.finish(nil, from: id) }
    }
}

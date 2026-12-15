//
//  ArtworkCache.swift
//  Binge
//
//  Posters and stills saved on disk, so each is fetched or grabbed once:
//
//    ~/Library/Caches/Binge/Artwork/Posters/<id>-tmdb.jpg    from TMDB
//    ~/Library/Caches/Binge/Artwork/Posters/<id>-frame.jpg   grabbed from a file
//    ~/Library/Caches/Binge/Artwork/Stills/…                 the same for episodes
//
//  <id> is a hash of the show's key or the episode's fingerprint, so file
//  names never contain your paths. A test library (`-LibraryStorePath`)
//  keeps its artwork in an Artwork folder next to its store instead.
//  macOS may empty Caches to free space; Binge just fetches again.
//

import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ArtworkCache: Sendable {
    enum Kind: String, Sendable {
        case poster = "Posters"
        case still = "Stills"
    }

    enum Source: String, Sendable {
        case tmdb
        case frame
        /// The poster a show's binge.json names. The copy here is for
        /// when that folder isn't connected.
        case seriesFile
    }

    let root: URL

    @MainActor
    static var defaultRoot: URL {
        if LibraryDatabase.usesCustomStore {
            return LibraryDatabase.storeURL.deletingLastPathComponent().appending(path: "Artwork")
        }
        return URL.cachesDirectory.appending(path: "Binge/Artwork")
    }

    func fileURL(_ kind: Kind, id: String, source: Source) -> URL {
        root.appending(path: kind.rawValue).appending(path: "\(Self.hashedName(id))-\(source.rawValue).jpg")
    }

    func read(_ kind: Kind, id: String, source: Source) -> Data? {
        try? Data(contentsOf: fileURL(kind, id: id, source: source))
    }

    func write(_ data: Data, _ kind: Kind, id: String, source: Source) throws {
        let url = fileURL(kind, id: id, source: source)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Deletes everything saved.
    func clear() throws {
        guard FileManager.default.fileExists(atPath: root.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: root)
    }

    /// Bytes used on disk.
    func size() -> Int64 {
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    /// The first 16 hex digits of the id's SHA-256.
    static func hashedName(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// A finished picture on its way to the main actor. Safe to hand over:
/// a CGImage never changes once it's made.
struct DecodedImage: @unchecked Sendable {
    let cgImage: CGImage
}

/// JPEG encoding and resizing, off the main thread.
enum ImageData {
    /// A JPEG of the image.
    static func jpeg(_ image: CGImage, quality: Double = 0.82) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The image re-encoded as a JPEG no wider or taller than `maxPixels`
    /// (TMDB's full-size stills are often 1920 wide; cards need about 640).
    static func downscaled(_ data: Data, maxPixels: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return jpeg(image)
    }

    /// The picture unpacked and ready to draw, no bigger than `maxPixels`.
    /// (An image made straight from JPEG data is only unpacked when it's first
    /// drawn, on the main thread, which makes scrolling stutter.)
    static func decoded(_ data: Data, maxPixels: Int = 750) -> DecodedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(DecodedImage.init)
    }

    /// Width and height in pixels, for tests.
    static func pixelSize(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }
}

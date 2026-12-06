//
//  FileFingerprint.swift
//  Binge
//
//  A file's identity that survives renames and moves: a SHA-256 of its size,
//  its first 64 KB and its last 64 KB. Two different episodes practically never
//  share all three, and reading 128 KB is quick even over the network, where
//  hashing the first megabyte of thousands of NAS files would make the first
//  scan crawl.
//
//  Fingerprints are worked out once per file and reused while the file's size
//  and modification date stay the same.
//

import CryptoKit
import Foundation

enum FileFingerprint {
    /// How much is read from each end of the file.
    static let chunkSize = 64 * 1024

    /// "v1-" plus 32 hex digits. Throws if the file can't be read.
    static func make(path: String) throws -> String {
        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        defer { try? handle.close() }

        let size = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        let head = try handle.read(upToCount: chunkSize) ?? Data()
        var tail = Data()
        if size > UInt64(chunkSize) {
            try handle.seek(toOffset: size - UInt64(chunkSize))
            tail = try handle.read(upToCount: chunkSize) ?? Data()
        }

        var hasher = SHA256()
        withUnsafeBytes(of: size.littleEndian) { hasher.update(bufferPointer: $0) }
        hasher.update(data: head)
        hasher.update(data: tail)
        let hex = hasher.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
        return "v1-" + hex
    }
}

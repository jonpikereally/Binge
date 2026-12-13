//
//  LibraryScanner.swift
//  Binge
//
//  Walks one library folder and lists its video files, and reads any
//  binge.json series files on the way (SeriesFile.swift). File system work only,
//  run off the main thread; deciding what the files mean (shows, moves,
//  missing files) is Library's job.
//
//  Skipped: hidden files (including the "._" files macOS leaves on NAS shares),
//  Synology's @eaDir thumbnail folders and #recycle bin, other system folders,
//  and "sample" clips.
//

import Foundation

/// One video file a scan found.
struct ScannedFile: Sendable {
    let path: String
    /// The library folder it's in.
    let folderPath: String
    /// The path inside that folder, e.g. "The Office/Season 2/file.mkv".
    let relativePath: String
    let size: Int64
    let modifiedAt: Date
    /// Nil if the file couldn't be read.
    let fingerprint: String?
}

/// What Binge already knows about a file, so an unchanged file isn't read again.
struct KnownFile: Sendable {
    let size: Int64
    let modifiedAt: Date
    let fingerprint: String?

    func matches(size: Int64, modifiedAt date: Date) -> Bool {
        // Network shares can round modification times, so allow a second.
        self.size == size && abs(modifiedAt.timeIntervalSince(date)) < 1
    }
}

/// How scanning one library folder went.
enum FolderScanResult: Sendable {
    /// `unreadable`: files and subfolders that couldn't be read.
    case scanned(files: [ScannedFile], unreadable: [String], remountURL: String?,
                 seriesFiles: [ScannedSeriesFile] = [])
    /// The folder isn't there: NAS off, share not mounted, drive unplugged.
    case offline
    /// The folder is there but Binge may not look inside.
    case notReadable(String)
    /// Something else went wrong before the scan could start.
    case failed(String)
}

enum LibraryScanner {

    /// File types the library picks up. (DVD .vob pieces are left out: one
    /// disc is dozens of them, and they'd swamp Unsorted.)
    static let videoExtensions: Set<String> = [
        "mkv", "mp4", "m4v", "avi", "mov", "wmv", "asf", "ts", "m2ts", "mts",
        "webm", "flv", "f4v", "mpg", "mpeg", "ogv", "ogm", "divx", "xvid", "rmvb", "3gp",
    ]

    /// Folder names (lower case) never looked inside.
    static let skippedFolders: Set<String> = [
        "@eadir", "#recycle", "#snapshot", "$recycle.bin", "lost+found",
        ".appledouble", ".trashes", ".spotlight-v100", ".fseventsd",
        "system volume information", "sample", "samples", "video_ts", "audio_ts",
    ]

    /// How long to wait for a network folder to answer before calling it offline.
    static let reachabilityTimeout: TimeInterval = 10

    /// Scans one library folder. `known` maps paths to what the library already
    /// has on file, so unchanged files keep their fingerprints without being read.
    static func scan(folderPath: String, known: [String: KnownFile]) async -> FolderScanResult {
        guard await folderAnswers(folderPath) else { return .offline }
        return await Task.detached(priority: .utility) {
            scanNow(folderPath: folderPath, known: known)
        }.value
    }

    /// Whether the folder exists, giving up after `reachabilityTimeout`. A NAS
    /// that drops off the network can leave a mounted share that blocks every
    /// file check for a minute or more.
    static func folderAnswers(_ path: String) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            DispatchQueue.global(qos: .utility).async {
                var isFolder: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
                once.resume(exists && isFolder.boolValue)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + reachabilityTimeout) {
                once.resume(false)
            }
        }
    }

    /// The scan itself. Blocking; call off the main thread.
    static func scanNow(folderPath: String, known: [String: KnownFile]) -> FolderScanResult {
        let fileManager = FileManager.default
        let root = URL(fileURLWithPath: folderPath, isDirectory: true)

        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: folderPath, isDirectory: &isFolder), isFolder.boolValue else {
            return .offline
        }
        do {
            _ = try fileManager.contentsOfDirectory(atPath: folderPath)
        } catch {
            return isPermissionError(error) ? .notReadable(error.localizedDescription) : .failed(error.localizedDescription)
        }

        // The walker hands back real paths (/private/tmp/…), which can differ
        // from the stored folder path (/tmp/…). Every file's path is rebuilt
        // from the stored folder path so the two always match.
        let realRoot = (try? root.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath) ?? folderPath
        func relativePath(of url: URL) -> String {
            let path = url.path(percentEncoded: false)
            for prefix in [realRoot, folderPath] where LibraryPath.isInside(path, prefix) {
                return LibraryPath.relative(path, to: prefix)
            }
            return url.lastPathComponent
        }

        let problems = ProblemList()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let walker = fileManager.enumerator(
            at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, _ in
                problems.add(url.path(percentEncoded: false))
                return true   // carry on with the rest
            }
        ) else {
            return .failed("macOS couldn't list the folder's contents.")
        }

        var files: [ScannedFile] = []
        var seriesFiles: [ScannedSeriesFile] = []
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
                problems.add(url.path(percentEncoded: false))
                continue
            }
            let name = url.lastPathComponent
            if values.isDirectory == true {
                if skippedFolders.contains(name.lowercased()) { walker.skipDescendants() }
                continue
            }
            if values.isRegularFile == true, name.lowercased() == SeriesFile.fileName {
                seriesFiles.append(.load(path: folderPath + "/" + relativePath(of: url), size: values.fileSize ?? 0))
                continue
            }
            guard values.isRegularFile == true,
                  videoExtensions.contains(url.pathExtension.lowercased()),
                  !isSample(name) else { continue }

            let relative = relativePath(of: url)
            let path = folderPath + "/" + relative
            let size = Int64(values.fileSize ?? 0)
            let modified = values.contentModificationDate ?? .distantPast

            var fingerprint: String?
            if let previous = known[path], previous.matches(size: size, modifiedAt: modified),
               let saved = previous.fingerprint {
                fingerprint = saved
            } else {
                fingerprint = try? FileFingerprint.make(path: path)
                if fingerprint == nil { problems.add(path) }
            }

            files.append(ScannedFile(
                path: path, folderPath: folderPath, relativePath: relative,
                size: size, modifiedAt: modified, fingerprint: fingerprint
            ))
        }

        let remount = try? root.resourceValues(forKeys: [.volumeURLForRemountingKey]).volumeURLForRemounting
        return .scanned(files: files, unreadable: problems.items, remountURL: remount?.absoluteString,
                        seriesFiles: seriesFiles)
    }

    /// "show.s01e01.sample.mkv", "Sample.mkv" and the like.
    static func isSample(_ fileName: String) -> Bool {
        let base = (fileName as NSString).deletingPathExtension.lowercased()
        guard base.hasSuffix("sample") else { return false }
        let before = base.dropLast("sample".count)
        return before.isEmpty || " ._-".contains(before.last!)
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError { return true }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain,
           underlying.code == Int(EPERM) || underlying.code == Int(EACCES) { return true }
        return false
    }
}

/// Paths inside library folders.
enum LibraryPath {
    /// The form folder paths are stored in: absolute, symlinks resolved, no trailing slash.
    static func normalized(_ url: URL) -> String {
        var path = url.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        return path
    }

    /// Whether `path` is somewhere inside `folder`.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return path.hasPrefix(prefix)
    }

    /// Same folder, or one inside the other.
    static func overlaps(_ a: String, _ b: String) -> Bool {
        a == b || isInside(a, b) || isInside(b, a)
    }

    /// `path` relative to `folder`, e.g. "The Office/Season 1/file.mkv".
    static func relative(_ path: String, to folder: String) -> String {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        guard path.hasPrefix(prefix) else { return (path as NSString).lastPathComponent }
        return String(path.dropFirst(prefix.count))
    }
}

/// Resumes a continuation once, whichever of several callers gets there first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }

    func resume(_ value: Bool) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

/// Collects unreadable paths from the enumerator's error callback.
private final class ProblemList: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []

    func add(_ path: String) {
        lock.lock(); list.append(path); lock.unlock()
    }

    var items: [String] {
        lock.lock(); defer { lock.unlock() }
        return list
    }
}

//
//  LibraryScanTests.swift
//  BingeTests
//
//  Scanning real folders of (fake) video files into an in-memory library:
//  grouping, Unsorted, junk that's skipped, and the rules that protect watch
//  progress — renames and moves keep their records, offline or emptied
//  folders change nothing, deleted files are only marked missing.
//
//  Every test works in its own temporary folder, never your real library.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

/// A temporary library folder called "TV" (or another name) full of small fake videos.
struct TempFolder {
    let url: URL
    /// The folder's path as the library stores it.
    var path: String { LibraryPath.normalized(url) }

    init(_ name: String = "TV") throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: "BingeTests-\(UUID().uuidString)")
        let folder = parent.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = URL(fileURLWithPath: LibraryPath.normalized(folder))
    }

    /// Writes a file whose contents are unique to its name, so fingerprints differ.
    @discardableResult
    func add(_ relativePath: String, contents: String? = nil) throws -> URL {
        let file = url.appending(path: relativePath)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data((contents ?? relativePath).utf8)
        data.append(Data(repeating: 7, count: 2_000))
        try data.write(to: file)
        return file
    }

    func move(_ from: String, to: String) throws {
        let destination = url.appending(path: to)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url.appending(path: from), to: destination)
    }

    func remove(_ relativePath: String) throws {
        try FileManager.default.removeItem(at: url.appending(path: relativePath))
    }

    /// Renames the folder away and back, like a NAS share unmounting and mounting.
    func takeOffline() throws {
        try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("away"))
    }

    func bringOnline() throws {
        try FileManager.default.moveItem(at: url.appendingPathExtension("away"), to: url)
    }

    func delete() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

@MainActor
@Suite(.serialized)
struct LibraryScanTests {

    private func makeLibrary() -> (Library, ErrorCenter) {
        let errors = ErrorCenter(writesLog: false)
        return (Library(container: LibraryDatabase.inMemory(), errors: errors), errors)
    }

    /// Shows with at least one episode present, by title.
    private func visibleShows(_ library: Library) -> [Show] {
        library.fetch(Show.self).filter { !$0.presentEpisodes.isEmpty }.sorted { $0.title < $1.title }
    }

    private func unsorted(_ library: Library) -> [Episode] {
        library.fetch(Episode.self).filter { $0.season == nil && !$0.isMissing }
    }

    private func episode(_ library: Library, named fileName: String) -> Episode? {
        library.fetch(Episode.self).first { $0.fileName == fileName }
    }

    @Test func extrasBecomeTheShowsSpecials() async throws {
        let folder = try TempFolder("Larry's Show")   // the library folder is the show itself
        defer { folder.delete() }
        try folder.add("Season 1 (2000)/Larry's Show S01E01.avi")
        try folder.add("Season 2/Larrys.Show.2000.S02E01.avi")
        try folder.add("Specials/Larry's Show S00E01 Reunion.avi")
        try folder.add("Extras/Larry's Show Extra - Interview (Part 10).avi")
        try folder.add("Extras/Larry's Show Extra - Interview (Part 2).avi")
        try folder.add("Extras/Larry's Show Extra - A Moment.avi")

        let (library, _) = makeLibrary()
        await library.addFolder(folder.url)
        #expect(unsorted(library).isEmpty)
        let shows = visibleShows(library).filter { $0.title == "Larry's Show" }
        #expect(shows.count == 1)
        func specials() -> [String] {
            (shows.first?.presentEpisodes ?? []).filter { $0.season == 0 }
                .map { "\($0.number ?? -1) \($0.title ?? "?")" }
        }
        let expected = ["1 Reunion", "2 A Moment", "3 Interview (Part 2)", "4 Interview (Part 10)"]
        #expect(specials() == expected)

        // A new extra shifts the numbers, but progress stays with its file.
        let partTwo = try #require(episode(library, named: "Larry's Show Extra - Interview (Part 2).avi"))
        partTwo.positionMs = 60_000
        try folder.add("Extras/Larry's Show Extra - Bloopers.avi")
        await library.rescan()
        #expect(partTwo.number == 4)
        #expect(partTwo.positionMs == 60_000)
        #expect(partTwo.title == "Interview (Part 2)")

        // Hand-set details win, and clearing them puts it back.
        library.setManualInfo(for: partTwo, showName: "Larry's Show", season: 1, number: 9, title: nil)
        await library.rescan()
        #expect(partTwo.season == 1 && partTwo.number == 9)
        library.clearManualInfo(for: partTwo)
        #expect(partTwo.season == 0 && partTwo.number == 4)
    }

    /// Libraries from 1.4 and earlier made "(Part 1)" extras into shows of their own.
    @Test func oldShowsMadeFromExtrasGoAway() async throws {
        let folder = try TempFolder("Larry's Show")
        defer { folder.delete() }
        try folder.add("Season 1/Larry's Show S01E01.avi")
        try folder.add("Extras/Larry's Show Extra - Interview (Part 1).avi")
        let (library, _) = makeLibrary()
        await library.addFolder(folder.url)
        let extra = try #require(episode(library, named: "Larry's Show Extra - Interview (Part 1).avi"))
        let old = Show(key: "larrys show extra interview", title: "Larry's Show Extra - Interview", year: nil)
        library.context.insert(old)
        extra.show = old
        extra.season = 1
        extra.isWatched = true

        await library.rescan()
        #expect(library.fetch(Show.self).map(\.title) == ["Larry's Show"])
        #expect(extra.season == 0 && extra.number == 1 && extra.isWatched)
    }

    @Test func groupsShowsSeasonsAndUnsorted() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("The Office/Season 1/The.Office.S01E01.mkv")
        try tv.add("The Office/Season 1/The.Office.S01E02.mkv")
        try tv.add("The Office/Season 2/The Office - S02E01 - The Dundies.mp4")
        try tv.add("Severance/Season 1/Severance.S01E01.mkv")
        try tv.add("Random clip.mkv")
        // None of these count:
        try tv.add("notes.txt")
        try tv.add("@eaDir/The.Office.S01E01.mkv/SYNOVIDEO_VIDEO_SCREENSHOT.jpg")
        try tv.add("@eaDir/Thumb.S01E09.mkv")
        try tv.add("#recycle/Old.Show.S01E01.mkv")
        try tv.add("The Office/Season 1/._The.Office.S01E01.mkv")
        try tv.add("The Office/Season 1/The.Office.S01E01.sample.mkv")

        let (library, errors) = makeLibrary()
        #expect(await library.addFolder(tv.url))
        #expect(errors.current == nil)
        #expect(library.status(of: tv.path) == .online(videoCount: 5, unreadableCount: 0))

        let shows = visibleShows(library)
        #expect(shows.map(\.title) == ["Severance", "The Office"])
        let office = try #require(shows.last)
        #expect(office.presentEpisodes.map(\.seasonEpisodeLabel) == ["S1E1", "S1E2", "S2E1"])
        #expect(office.presentEpisodes.last?.title == "The Dundies")
        #expect(unsorted(library).map(\.fileName) == ["Random clip.mkv"])
    }

    @Test func renamedFileKeepsItsRecord() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        try tv.add("Show/Season 1/Show.S01E02.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let id = try #require(episode(library, named: "Show.S01E02.mkv")).persistentModelID

        try tv.move("Show/Season 1/Show.S01E02.mkv", to: "Show/Season 1/Show - S01E02 - Second.mkv")
        await library.rescan()

        let all = library.fetch(Episode.self)
        #expect(all.count == 2)
        let renamed = try #require(all.first { $0.persistentModelID == id })
        #expect(renamed.fileName == "Show - S01E02 - Second.mkv")
        #expect(renamed.title == "Second")
        #expect(!renamed.isMissing)
    }

    @Test func watchProgressFollowsARenamedFile() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        let original = try tv.add("Show/Season 1/Show.S01E01.mkv")
        try tv.add("Show/Season 1/Show.S01E02.mkv")
        let (library, errors) = makeLibrary()
        let watch = WatchProgress(library: library, errors: errors, rules: { .standard })
        await library.addFolder(tv.url)

        // Watched 10 minutes of a 45-minute episode, as the player reports it.
        watch.record(PlaybackSnapshot(url: original, reason: .closed, positionMs: 600_000,
                                      durationMs: 2_700_000, didStart: true, reachedEnd: false))
        let first = try #require(episode(library, named: "Show.S01E01.mkv"))
        #expect(first.positionMs == 600_000)

        try tv.move("Show/Season 1/Show.S01E01.mkv", to: "Show/S01/Show - S01E01 - Pilot.mkv")
        await library.rescan()

        let renamed = try #require(episode(library, named: "Show - S01E01 - Pilot.mkv"))
        #expect(renamed.persistentModelID == first.persistentModelID)
        #expect(renamed.positionMs == 600_000)
        #expect(watch.startPoint(for: renamed) == 600_000)
    }

    @Test func fileMovedToAnotherLibraryFolderKeepsItsRecord() async throws {
        let nas = try TempFolder("NAS TV")
        let local = try TempFolder("Local TV")
        defer { nas.delete(); local.delete() }
        try nas.add("Show/Season 1/Show.S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(nas.url)
        await library.addFolder(local.url)
        let id = try #require(episode(library, named: "Show.S01E01.mkv")).persistentModelID

        try FileManager.default.createDirectory(at: local.url.appending(path: "Show"), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: nas.url.appending(path: "Show/Season 1/Show.S01E01.mkv"),
                                         to: local.url.appending(path: "Show/Show.S01E01.mkv"))
        await library.rescan()

        let all = library.fetch(Episode.self)
        #expect(all.count == 1)
        #expect(all.first?.persistentModelID == id)
        #expect(all.first?.folderPath == local.path)
        #expect(all.first?.isMissing == false)
    }

    /// The iPad: Files mounts the NAS share under a new path, and the saved
    /// folder permission now points there. Everything moves with it.
    @Test func relocatedFolderKeepsEpisodesAndProgress() async throws {
        let old = try TempFolder("TV")
        let new = try TempFolder("TV")
        defer { old.delete(); new.delete() }
        let file = try old.add("Show/Season 1/Show.S01E01.mkv")
        try old.add("Show/Season 1/Show.S01E02.mkv")
        let (library, errors) = makeLibrary()
        let watch = WatchProgress(library: library, errors: errors, rules: { .standard })
        await library.addFolder(old.url)
        watch.record(PlaybackSnapshot(url: file, reason: .closed, positionMs: 600_000,
                                      durationMs: 2_700_000, didStart: true, reachedEnd: false))
        let id = try #require(episode(library, named: "Show.S01E01.mkv")).persistentModelID

        // The same share, now at a different path.
        try FileManager.default.removeItem(at: new.url)
        try FileManager.default.moveItem(at: old.url, to: new.url)
        library.relocateFolder(from: old.path, to: new.path)
        await library.rescan()

        #expect(library.fetch(LibraryFolder.self).map(\.path) == [new.path])
        let all = library.fetch(Episode.self)
        #expect(all.count == 2)
        #expect(all.allSatisfy { $0.folderPath == new.path && !$0.isMissing && LibraryPath.isInside($0.path, new.path) })
        let moved = try #require(episode(library, named: "Show.S01E01.mkv"))
        #expect(moved.persistentModelID == id)
        #expect(moved.positionMs == 600_000)
        #expect(library.status(of: new.path).isReachable)
    }

    @Test func relocatingOntoAnotherLibraryFolderDoesNothing() async throws {
        let first = try TempFolder("One")
        let second = try TempFolder("Two")
        defer { first.delete(); second.delete() }
        try first.add("Show/Season 1/Show.S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(first.url)
        await library.addFolder(second.url)

        library.relocateFolder(from: first.path, to: second.path)

        #expect(Set(library.fetch(LibraryFolder.self).map(\.path)) == [first.path, second.path])
        #expect(library.fetch(Episode.self).first?.folderPath == first.path)
    }

    @Test func offlineFolderKeepsEverything() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        try tv.add("Show/Season 1/Show.S01E02.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)

        try tv.takeOffline()
        await library.rescan()
        #expect(library.status(of: tv.path) == .offline(looksEmpty: false))
        let episodes = library.fetch(Episode.self)
        #expect(episodes.count == 2)
        #expect(episodes.allSatisfy { !$0.isMissing && !library.isPlayable($0) })
        #expect(visibleShows(library).map(\.title) == ["Show"])

        try tv.bringOnline()
        await library.rescan()
        #expect(library.status(of: tv.path) == .online(videoCount: 2, unreadableCount: 0))
        #expect(library.fetch(Episode.self).allSatisfy { library.isPlayable($0) })
    }

    @Test func emptiedFolderIsTreatedAsOffline() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)

        try tv.remove("Show")
        await library.rescan()
        #expect(library.status(of: tv.path) == .offline(looksEmpty: true))
        #expect(library.fetch(Episode.self).allSatisfy { !$0.isMissing })
    }

    @Test func deletedFileIsMissingNotForgotten() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        try tv.add("Show/Season 1/Show.S01E02.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let id = try #require(episode(library, named: "Show.S01E02.mkv")).persistentModelID

        try tv.remove("Show/Season 1/Show.S01E02.mkv")
        await library.rescan()
        #expect(library.fetch(Episode.self).count == 2)
        #expect(episode(library, named: "Show.S01E02.mkv")?.isMissing == true)
        #expect(visibleShows(library).first?.presentEpisodes.count == 1)

        // The same file back somewhere else is recognised.
        try tv.add("Show/Show.S01E02.mkv", contents: "Show/Season 1/Show.S01E02.mkv")
        await library.rescan()
        let back = try #require(library.fetch(Episode.self).first { $0.persistentModelID == id })
        #expect(!back.isMissing)
        #expect(back.path.hasSuffix("Show/Show.S01E02.mkv"))
    }

    @Test func overlappingFolderIsRefused() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        let (library, errors) = makeLibrary()
        await library.addFolder(tv.url)

        let added = await library.addFolder(tv.url.appending(path: "Show"))
        #expect(!added)
        #expect(errors.current?.code == .folderOverlaps)
        #expect(library.fetch(LibraryFolder.self).count == 1)
    }

    @Test func removingAndReAddingAFolderRestoresEpisodes() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let id = try #require(library.fetch(Episode.self).first).persistentModelID

        let folder = try #require(library.fetch(LibraryFolder.self).first)
        library.removeFolder(folder)
        #expect(library.fetch(Episode.self).allSatisfy { $0.isMissing })
        #expect(visibleShows(library).isEmpty)

        await library.addFolder(tv.url)
        let restored = try #require(library.fetch(Episode.self).first)
        #expect(restored.persistentModelID == id)
        #expect(!restored.isMissing)
    }

    @Test func manualFixSurvivesRescans() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Random clip.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)
        let clip = try #require(unsorted(library).first)

        library.setManualInfo(for: clip, showName: "home videos", season: 1, number: 3, title: " Beach ")
        await library.rescan()
        #expect(clip.show?.title == "Home Videos")
        #expect(clip.seasonEpisodeLabel == "S1E3")
        #expect(clip.title == "Beach")
        #expect(clip.isManual)

        library.clearManualInfo(for: clip)
        #expect(clip.show == nil)
        #expect(clip.season == nil)
        #expect(visibleShows(library).isEmpty)
    }

    @Test func showWithAndWithoutYearAreOneShow() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Doctor Who (2005)/Season 1/Doctor.Who.S01E01.mkv")
        try tv.add("Doctor.Who.S02E01.mkv")
        let (library, _) = makeLibrary()
        await library.addFolder(tv.url)

        let shows = visibleShows(library)
        #expect(shows.count == 1)
        #expect(shows.first?.displayTitle == "Doctor Who (2005)")
        #expect(shows.first?.presentEpisodes.count == 2)
    }

    @Test func playingAnOfflineEpisodeReportsBG201() async throws {
        let tv = try TempFolder()
        defer { tv.delete() }
        try tv.add("Show/Season 1/Show.S01E01.mkv")
        let (library, errors) = makeLibrary()
        await library.addFolder(tv.url)
        let episode = try #require(library.fetch(Episode.self).first)

        try tv.takeOffline()
        await library.rescan()
        let player = PlayerController(errors: errors)
        library.play(episode, with: player)
        #expect(errors.current?.code == .folderOffline)
        #expect(!player.hasMedia)
    }
}

struct FileFingerprintTests {
    private func write(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "BingeTests-\(UUID().uuidString).mkv")
        try data.write(to: url)
        return url
    }

    @Test func sameContentsSameFingerprint() throws {
        let data = Data((0..<300_000).map { UInt8($0 % 251) })
        let a = try write(data), b = try write(data)
        defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
        #expect(try FileFingerprint.make(path: a.path) == FileFingerprint.make(path: b.path))
        #expect(try FileFingerprint.make(path: a.path).hasPrefix("v1-"))
    }

    @Test func differentStartEndOrSizeChangesIt() throws {
        let original = Data((0..<300_000).map { UInt8($0 % 251) })
        var head = original; head[10] ^= 0xFF
        var tail = original; tail[original.count - 10] ^= 0xFF
        let longer = original + Data([1])
        let urls = try [original, head, tail, longer].map(write)
        defer { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
        let prints = try urls.map { try FileFingerprint.make(path: $0.path) }
        #expect(Set(prints).count == 4)
    }

    @Test func smallFilesWork() throws {
        let url = try write(Data("tiny".utf8))
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: Never.self) { try FileFingerprint.make(path: url.path) }
    }

    @Test func missingFileThrows() {
        #expect(throws: (any Error).self) { try FileFingerprint.make(path: "/nonexistent/binge/file.mkv") }
    }
}

struct LibraryPathTests {
    @Test func insideAndOverlap() {
        #expect(LibraryPath.isInside("/Volumes/TV/Show/a.mkv", "/Volumes/TV"))
        #expect(!LibraryPath.isInside("/Volumes/TV2/a.mkv", "/Volumes/TV"))
        #expect(LibraryPath.overlaps("/Volumes/TV", "/Volumes/TV/Show"))
        #expect(LibraryPath.overlaps("/Volumes/TV", "/Volumes/TV"))
        #expect(!LibraryPath.overlaps("/Volumes/TV", "/Volumes/TV2"))
    }

    @Test func relativePaths() {
        #expect(LibraryPath.relative("/Volumes/TV/Show/Season 1/a.mkv", to: "/Volumes/TV") == "Show/Season 1/a.mkv")
        #expect(LibraryPath.relative("/Elsewhere/a.mkv", to: "/Volumes/TV") == "a.mkv")
    }

    @Test(arguments: [
        ("show.s01e01.sample.mkv", true),
        ("Sample.mkv", true),
        ("show-sample.mp4", true),
        ("Example.mkv", false),
        ("Show.S01E01.mkv", false),
    ])
    func samples(_ name: String, _ isSample: Bool) {
        #expect(LibraryScanner.isSample(name) == isSample)
    }
}

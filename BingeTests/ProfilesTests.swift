//
//  ProfilesTests.swift
//  BingeTests
//
//  Each person keeps their own progress, switching never loses or mixes any,
//  and a library from before profiles opens with its progress intact.
//

import Foundation
import SwiftData
import Testing
@testable import Binge

@MainActor
@Suite(.serialized)
struct ProfilesTests {
    private func make() -> (Profiles, Library, ErrorCenter) {
        let errors = ErrorCenter(writesLog: false)
        let library = Library(container: LibraryDatabase.inMemory(), errors: errors)
        return (Profiles(library: library, errors: errors), library, errors)
    }

    private func addEpisode(_ library: Library, _ number: Int, show: Show? = nil) -> Episode {
        let episode = Episode(path: "/Volumes/TV/Show/S01E0\(number).mkv", folderPath: "/Volumes/TV",
                              fileSize: 1_000, modifiedAt: .now, fingerprint: nil)
        library.context.insert(episode)
        episode.season = 1
        episode.number = number
        episode.show = show
        return episode
    }

    private func profile(_ profiles: Profiles, _ name: String) throws -> Profile {
        try #require(profiles.all.first { $0.name == name })
    }

    @Test func startsWithOneProfileAndNoQuestion() {
        let (profiles, _, errors) = make()
        #expect(profiles.all.map(\.name) == ["Me"])
        #expect(profiles.active?.name == "Me")
        #expect(!profiles.needsChoice)
        #expect(errors.current == nil)
    }

    @Test func everyoneKeepsTheirOwnProgress() throws {
        let (profiles, library, errors) = make()
        let show = Show(key: "show", title: "Show", year: nil)
        library.context.insert(show)
        let one = addEpisode(library, 1, show: show)
        let two = addEpisode(library, 2, show: show)
        let watchedAt = Date(timeIntervalSince1970: 1_000)
        one.isWatched = true
        one.watchedAt = watchedAt
        two.positionMs = 600_000
        two.durationMs = 1_200_000
        two.lastPlayedAt = Date(timeIntervalSince1970: 2_000)
        show.preferredAudioTrack = "English"
        show.preferredSubtitleTrack = ""

        #expect(profiles.add(name: "Sam"))
        #expect(profiles.active?.name == "Me", "Adding someone doesn't switch to them")
        #expect(profiles.choose(try profile(profiles, "Sam")))

        #expect(!one.isWatched && one.watchedAt == nil)
        #expect(two.positionMs == 0 && two.lastPlayedAt == nil)
        #expect(two.durationMs == 1_200_000, "The length belongs to the file, not the person")
        #expect(show.preferredAudioTrack == nil && show.preferredSubtitleTrack == nil)
        #expect(HomeRows.nextUp(from: [show]).isEmpty)

        one.positionMs = 50_000
        show.preferredAudioTrack = "French"
        #expect(profiles.choose(try profile(profiles, "Me")))
        #expect(one.isWatched && one.watchedAt == watchedAt && one.positionMs == 0)
        #expect(two.positionMs == 600_000 && two.lastPlayedAt == Date(timeIntervalSince1970: 2_000))
        #expect(show.preferredAudioTrack == "English" && show.preferredSubtitleTrack == "")

        #expect(profiles.choose(try profile(profiles, "Sam")))
        #expect(one.positionMs == 50_000 && !one.isWatched)
        #expect(show.preferredAudioTrack == "French")

        // Nothing piles up: only Me's two episodes are put away now.
        let saved = try ModelContext(library.container).fetch(FetchDescriptor<SavedProgress>())
        #expect(saved.count == 2)
        #expect(saved.allSatisfy { $0.profile?.name == "Me" })
        #expect(errors.current == nil)
    }

    @Test func thePlayerClosesBeforeTheSwap() throws {
        let (profiles, library, _) = make()
        let episode = addEpisode(library, 1)
        profiles.add(name: "Sam")
        var closes = 0
        // Closing saves the place, as the real player does.
        profiles.closePlayer = {
            closes += 1
            episode.positionMs = 90_000
        }

        profiles.choose(try profile(profiles, "Sam"))
        #expect(episode.positionMs == 0, "Sam doesn't get Me's place")
        profiles.closePlayer = {}
        profiles.choose(try profile(profiles, "Me"))
        #expect(episode.positionMs == 90_000)

        profiles.closePlayer = { closes += 1 }
        profiles.choose(try profile(profiles, "Me"))
        #expect(closes == 1, "Picking whoever is already watching leaves the player alone")
    }

    @Test func asksWhoIsWatchingOnTheNextLaunch() throws {
        let (profiles, library, errors) = make()
        profiles.add(name: "Sam")
        #expect(!profiles.needsChoice, "Not straight after adding someone")
        profiles.choose(try profile(profiles, "Sam"))

        let next = Profiles(library: library, errors: errors)
        #expect(next.needsChoice)
        #expect(next.active?.name == "Sam")
        next.choose(try profile(next, "Sam"))
        #expect(!next.needsChoice)
    }

    @Test func removingWhoeverIsWatchingBringsBackTheOther() throws {
        let (profiles, library, errors) = make()
        let episode = addEpisode(library, 1)
        episode.isWatched = true
        profiles.add(name: "Sam")
        profiles.choose(try profile(profiles, "Sam"))
        episode.positionMs = 40_000

        #expect(profiles.remove(try profile(profiles, "Sam")))
        #expect(profiles.all.map(\.name) == ["Me"])
        #expect(profiles.active?.name == "Me")
        #expect(episode.isWatched && episode.positionMs == 0)
        #expect(try library.context.fetch(FetchDescriptor<SavedProgress>()).isEmpty)

        #expect(!profiles.remove(try profile(profiles, "Me")), "The last one stays")
        #expect(profiles.all.count == 1)
        #expect(errors.current == nil)
    }

    @Test func removingSomeoneElseLeavesYourProgressAlone() throws {
        let (profiles, library, _) = make()
        let episode = addEpisode(library, 1)
        profiles.add(name: "Sam")
        profiles.choose(try profile(profiles, "Sam"))
        episode.positionMs = 40_000
        profiles.choose(try profile(profiles, "Me"))
        episode.positionMs = 70_000

        #expect(profiles.remove(try profile(profiles, "Sam")))
        #expect(episode.positionMs == 70_000)
        #expect(try library.context.fetch(FetchDescriptor<SavedProgress>()).isEmpty)
        #expect(try library.context.fetch(FetchDescriptor<Episode>()).count == 1)
    }

    @Test func namesAreTrimmedAndUnique() throws {
        let (profiles, _, _) = make()
        #expect(profiles.add(name: "  Sam "))
        #expect(!profiles.add(name: "sam"))
        #expect(!profiles.add(name: "   "))
        let sam = try profile(profiles, "Sam")
        #expect(!profiles.rename(sam, to: "ME"))
        #expect(profiles.rename(sam, to: "SAM"), "Changing only the capitals is fine")
        #expect(profiles.all.map(\.name) == ["Me", "SAM"])
        #expect(Set(profiles.all.map(\.color)).count == 2, "New profiles get an unused colour")
    }

    /// A library file written by Binge 1.2 opens, and its progress goes to "Me".
    @Test func aLibraryFromBeforeProfilesKeepsItsProgress() throws {
        let folder = URL.temporaryDirectory.appending(path: "BingeProfiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Library.store")

        try autoreleasepool {
            let schema = Schema([Binge12.LibraryFolder.self, Binge12.Show.self, Binge12.Episode.self])
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let show = Binge12.Show(key: "show", title: "Show")
            context.insert(show)
            let episode = Binge12.Episode(path: "/Volumes/TV/a.mkv")
            context.insert(episode)
            episode.show = show
            episode.positionMs = 123_000
            episode.isWatched = true
            try context.save()
        }

        let schema = LibraryDatabase.schema
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let errors = ErrorCenter(writesLog: false)
        let library = Library(container: container, errors: errors)
        let profiles = Profiles(library: library, errors: errors)
        let episode = try #require(try library.context.fetch(FetchDescriptor<Episode>()).first)
        #expect(episode.positionMs == 123_000 && episode.isWatched)
        #expect(episode.overview == nil && episode.show?.overview == nil)
        #expect(episode.show?.title == "Show")
        #expect(profiles.active?.name == "Me")

        profiles.add(name: "Sam")
        profiles.choose(try profile(profiles, "Sam"))
        profiles.choose(try profile(profiles, "Me"))
        #expect(episode.positionMs == 123_000 && episode.isWatched)
        #expect(errors.current == nil)
    }
}

/// The library's records as Binge 1.2 stored them. Don't update these when the
/// real ones change: they stand in for libraries already out there.
enum Binge12 {
    @Model final class LibraryFolder {
        @Attribute(.unique) var path: String
        var addedAt: Date
        var remountURL: String?
        var lastScanAt: Date?
        init(path: String) { self.path = path; addedAt = .now }
    }

    @Model final class Show {
        @Attribute(.unique) var key: String
        var title: String
        var year: Int?
        var addedAt: Date
        var preferredAudioTrack: String?
        var preferredSubtitleTrack: String?
        var tmdbID: Int?
        var tmdbPosterPath: String?
        var tmdbSearchedAt: Date?
        @Relationship(deleteRule: .nullify, inverse: \Binge12.Episode.show)
        var episodes: [Binge12.Episode] = []
        init(key: String, title: String) { self.key = key; self.title = title; addedAt = .now }
    }

    @Model final class Episode {
        @Attribute(.unique) var path: String
        var folderPath: String
        var fileSize: Int64
        var modifiedAt: Date
        var fingerprint: String?
        var isMissing: Bool = false
        var addedAt: Date
        var show: Binge12.Show?
        var season: Int?
        var number: Int?
        var lastNumber: Int?
        var title: String?
        var isManual: Bool = false
        var positionMs: Int = 0
        var durationMs: Int = 0
        var isWatched: Bool = false
        var watchedAt: Date?
        var lastPlayedAt: Date?
        init(path: String) {
            self.path = path
            folderPath = "/Volumes/TV"
            fileSize = 1
            modifiedAt = .now
            addedAt = .now
        }
    }
}

//
//  ArtworkTests.swift
//  BingeTests
//
//  Where each poster and still comes from: TMDB when there's a key and it
//  knows the show, a frame from the file otherwise, and the saved copy
//  after the first time. TMDB is a stand-in (TMDBStub), frames come from a
//  fake grabber, and the key lives in memory, never in the Keychain.
//

import Foundation
import Testing
@testable import Binge

/// Hands back a small JPEG for every grab and remembers what it was asked for.
@MainActor
final class FakeFrames: FrameGrabbing {
    private(set) var grabs: [(url: URL, position: Float)] = []
    var picture: Data? = testJPEG(width: 64, height: 36, gray: 0.2)

    func grab(_ url: URL, at position: Float, isWanted: () -> Bool) async -> Data? {
        grabs.append((url, position))
        await Task.yield()   // like a real grab, finish later
        return picture
    }
}

@MainActor
@Suite(.serialized)
final class ArtworkTests {
    private let errors = ErrorCenter(writesLog: false)
    private let library: Library
    private let cacheRoot = URL.temporaryDirectory.appending(path: "BingeArtworkTests-\(UUID().uuidString)")
    private let frames = FakeFrames()

    init() {
        library = Library(container: LibraryDatabase.inMemory(), errors: errors)
    }

    deinit {
        try? FileManager.default.removeItem(at: cacheRoot)
    }

    // MARK: Helpers

    /// A show with one season of `episodes` episodes.
    private func makeShow(_ title: String = "Doctor Who", year: Int? = 2005, episodes: Int = 2) -> Show {
        let show = Show(key: "\(title.lowercased())|\(year ?? 0)", title: title, year: year)
        library.context.insert(show)
        for number in 1...episodes {
            let episode = Episode(path: "/Volumes/TV/\(title)/Season 1/S01E0\(number).mkv", folderPath: "/Volumes/TV",
                                  fileSize: 1_000, modifiedAt: .now, fingerprint: "fp-\(title)-\(number)")
            library.context.insert(episode)
            episode.show = show
            episode.season = 1
            episode.number = number
        }
        try? library.context.save()
        return show
    }

    private func makeArtwork(key: String?, _ stub: TMDBStub, secrets: MemorySecretStore? = nil) -> Artwork {
        let artwork = Artwork(library: library, errors: errors, cache: ArtworkCache(root: cacheRoot),
                              secrets: secrets ?? MemorySecretStore(key), frames: frames,
                              session: stub.session, endpoints: stub.endpoints)
        artwork.settleDelay = .zero
        return artwork
    }

    /// TMDB knowing two Doctor Whos; the 2005 one has a poster and a still
    /// for its first episode only.
    private func doctorWhoTMDB(online: Box<Bool> = Box(true), keyAccepted: Box<Bool> = Box(true)) -> TMDBStub {
        let poster = testJPEG(width: 500, height: 750, gray: 0.8)
        let still = testJPEG(width: 1920, height: 1080, gray: 0.7)
        return TMDBStub { request in
            guard online.value else { throw URLError(.notConnectedToInternet) }
            guard keyAccepted.value else { return TMDBStub.rejected }
            switch request.url?.path() ?? "" {
            case "/3/authentication":
                return TMDBStub.json(#"{"success":true}"#)
            case "/3/search/tv":
                return TMDBStub.json("""
                {"results":[{"id":121,"name":"Doctor Who","first_air_date":"1963-11-23","poster_path":"/old.jpg"},
                            {"id":57243,"name":"Doctor Who","first_air_date":"2005-03-26","poster_path":"/dw.jpg"}]}
                """)
            case "/3/tv/57243/season/1":
                return TMDBStub.json(#"{"episodes":[{"episode_number":1,"still_path":"/rose.jpg"},{"episode_number":2,"still_path":null}]}"#)
            case "/t/p/w500/dw.jpg":
                return (200, poster)
            case "/t/p/original/rose.jpg":
                return (200, still)
            default:
                return TMDBStub.notFound
            }
        }
    }

    private func searches(_ stub: TMDBStub) -> Int {
        stub.paths.filter { $0 == "/3/search/tv" }.count
    }

    // MARK: A poster named in binge.json

    @Test func aSeriesFilePosterComesFirst() async throws {
        let show = makeShow()
        let file = URL.temporaryDirectory.appending(path: "poster-\(UUID().uuidString).jpg")
        try testJPEG(width: 1000, height: 1500, gray: 0.5).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        show.posterPath = file.path(percentEncoded: false)
        let artwork = makeArtwork(key: nil, doctorWhoTMDB())
        #expect(await artwork.poster(for: show)?.source == .seriesFile)

        try FileManager.default.removeItem(at: file)
        #expect(await artwork.poster(for: show)?.source == .frame, "Gone from the folder: back to the usual pictures")
    }

    @Test func moviesAreLookedUpAsMovies() async throws {
        let poster = testJPEG(width: 500, height: 750, gray: 0.8)
        let stub = TMDBStub { request in
            switch request.url?.path() ?? "" {
            case "/3/search/movie":
                return TMDBStub.json(#"{"results":[{"id":1,"title":"Fargo","release_date":"1996-03-08","poster_path":"/f.jpg"}]}"#)
            case "/t/p/w500/f.jpg": return (200, poster)
            default: return TMDBStub.notFound
            }
        }
        let show = makeShow("Fargo", year: 1996, episodes: 1)
        show.isMovie = true
        let artwork = makeArtwork(key: "0123456789abcdef0123456789abcdef", stub)
        #expect(await artwork.poster(for: show)?.source == .tmdb)
        #expect(!stub.paths.contains("/3/search/tv"))
        let file = try #require(show.episodes.first)
        #expect(await artwork.still(for: file)?.source == .frame)
    }

    // MARK: No key

    @Test func withoutAKeyThePosterIsAFrameGrabbedOnce() async throws {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let artwork = makeArtwork(key: nil, stub)

        #expect(await artwork.poster(for: show)?.source == .frame)
        #expect(frames.grabs.count == 1)
        #expect(frames.grabs.first?.url == show.presentEpisodes.first?.url)
        #expect(frames.grabs.first?.position == 0.33)

        #expect(await artwork.poster(for: show)?.source == .frame)   // from memory
        let relaunched = makeArtwork(key: nil, stub)
        #expect(await relaunched.poster(for: show)?.source == .frame) // from disk
        #expect(frames.grabs.count == 1)
        #expect(stub.requests.isEmpty)
        #expect(artwork.lastProblem == nil)
    }

    @Test func manyViewsAskingAtOnceGrabOnce() async {
        let show = makeShow()
        let artwork = makeArtwork(key: nil, doctorWhoTMDB())
        async let first = artwork.poster(for: show)
        async let second = artwork.poster(for: show)
        let both = await [first, second]
        #expect(both.allSatisfy { $0?.source == .frame })
        #expect(frames.grabs.count == 1)
    }

    @Test func aCardThatScrollsPastIsntGrabbed() async throws {
        let show = makeShow()
        let artwork = makeArtwork(key: nil, doctorWhoTMDB())
        artwork.settleDelay = .milliseconds(200)
        let passing = Task { await artwork.poster(for: show) }
        try await Task.sleep(for: .milliseconds(50))
        passing.cancel()   // what SwiftUI does when the card goes
        #expect(await passing.value == nil)
        #expect(frames.grabs.isEmpty)

        #expect(await artwork.poster(for: show)?.source == .frame, "Back in view: grabbed now")
        #expect(frames.grabs.count == 1)
        #expect(artwork.rememberedPoster(for: show)?.source == .frame)
    }

    @Test func aFileWithNoFrameIsLeftAloneForAWhile() async throws {
        let show = makeShow()
        let artwork = makeArtwork(key: nil, doctorWhoTMDB())
        artwork.retryDelay = .milliseconds(300)
        frames.picture = nil
        #expect(await artwork.poster(for: show) == nil)
        #expect(await artwork.poster(for: show) == nil)
        #expect(frames.grabs.count == 1)
        try await Task.sleep(for: .milliseconds(400))
        #expect(await artwork.poster(for: show) == nil)
        #expect(frames.grabs.count == 2)
    }

    @Test func nothingToShowWhenTheFileIsGone() async {
        let show = makeShow(episodes: 1)
        let episode = show.episodes[0]
        episode.isMissing = true
        let artwork = makeArtwork(key: nil, doctorWhoTMDB())
        #expect(await artwork.still(for: episode) == nil)
        #expect(frames.grabs.isEmpty)
    }

    // MARK: With a key

    @Test func aTMDBPosterWinsAndTheMatchIsRemembered() async {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let artwork = makeArtwork(key: "k3y", stub)

        #expect(await artwork.poster(for: show)?.source == .tmdb)
        #expect(show.tmdbID == 57243)
        #expect(show.tmdbPosterPath == "/dw.jpg")
        #expect(show.tmdbSearchedAt != nil)
        #expect(stub.paths == ["/3/search/tv", "/t/p/w500/dw.jpg"])
        #expect(frames.grabs.isEmpty)

        let relaunched = makeArtwork(key: "k3y", stub)
        #expect(await relaunched.poster(for: show)?.source == .tmdb)
        #expect(stub.paths.count == 2)   // from disk
    }

    @Test func episodeStillsComeFromTMDBShrunkToCardSize() async throws {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let artwork = makeArtwork(key: "k3y", stub)
        let (one, two) = (show.presentEpisodes[0], show.presentEpisodes[1])

        #expect(await artwork.still(for: one)?.source == .tmdb)
        let saved = try #require(ArtworkCache(root: cacheRoot).read(.still, id: "fp-Doctor Who-1", source: .tmdb))
        let size = try #require(ImageData.pixelSize(saved))
        #expect(size.width == 640 && size.height == 360)

        // TMDB has no still for episode 2: a frame a fifth of the way in.
        #expect(await artwork.still(for: two)?.source == .frame)
        #expect(frames.grabs.count == 1)
        #expect(frames.grabs.first?.url == two.url)
        #expect(frames.grabs.first?.position == 0.2)

        #expect(searches(stub) == 1)
        #expect(stub.paths.filter { $0.contains("/season/") }.count == 1)
    }

    @Test func aShowTMDBDoesntHaveGetsFramesAndIsntSearchedAgain() async {
        let show = makeShow("Home Videos", year: nil)
        let stub = doctorWhoTMDB()   // every search finds only Doctor Who
        let artwork = makeArtwork(key: "k3y", stub)

        #expect(await artwork.poster(for: show)?.source == .frame)
        #expect(show.tmdbID == nil)
        #expect(show.tmdbSearchedAt != nil)
        #expect(await artwork.still(for: show.presentEpisodes[0])?.source == .frame)

        let relaunched = makeArtwork(key: "k3y", stub)
        #expect(await relaunched.poster(for: show)?.source == .frame)
        #expect(searches(stub) == 1)
        #expect(artwork.lastProblem == nil)
    }

    @Test func unsortedEpisodesUseAFrameWithoutAskingTMDB() async {
        let episode = Episode(path: "/Volumes/TV/Random clip.mkv", folderPath: "/Volumes/TV",
                              fileSize: 1_000, modifiedAt: .now, fingerprint: "fp-clip")
        library.context.insert(episode)
        let stub = doctorWhoTMDB()
        let artwork = makeArtwork(key: "k3y", stub)
        #expect(await artwork.still(for: episode)?.source == .frame)
        #expect(stub.requests.isEmpty)
    }

    // MARK: Problems

    @Test func aRejectedKeyIsBG501AndTMDBIsLeftAlone() async {
        let show = makeShow()
        let stub = doctorWhoTMDB(keyAccepted: Box(false))
        let artwork = makeArtwork(key: "revoked", stub)

        #expect(await artwork.poster(for: show)?.source == .frame)
        #expect(artwork.lastProblem?.code == .tmdbKeyRejected)
        #expect(show.tmdbSearchedAt == nil)   // a failed search isn't "no match"
        #expect(await artwork.still(for: show.presentEpisodes[0])?.source == .frame)
        #expect(stub.requests.count == 1)
    }

    @Test func offlineIsBG502AndTMDBIsTriedAgainLater() async throws {
        let show = makeShow()
        let online = Box(false)
        let stub = doctorWhoTMDB(online: online)
        let artwork = makeArtwork(key: "k3y", stub)
        artwork.retryDelay = .milliseconds(300)

        #expect(await artwork.poster(for: show)?.source == .frame)
        #expect(artwork.lastProblem?.code == .tmdbUnreachable)
        #expect(await artwork.still(for: show.presentEpisodes[0])?.source == .frame)
        #expect(stub.requests.count == 1)   // paused

        online.value = true
        try await Task.sleep(for: .milliseconds(400))
        #expect(await artwork.poster(for: show)?.source == .tmdb)   // the frame is replaced
        #expect(artwork.lastProblem == nil)
    }

    @Test func aKeychainThatWontGiveUpTheKeyIsBG602() async {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let secrets = MemorySecretStore("k3y")
        secrets.failsToRead = true
        let artwork = makeArtwork(key: nil, stub, secrets: secrets)

        #expect(await artwork.poster(for: show)?.source == .frame)
        #expect(artwork.lastProblem?.code == .keychainReadFailed)
        #expect(stub.requests.isEmpty)
    }

    // MARK: Settings → Artwork

    @Test func savingAKeySwapsFramesForTMDBArtwork() async throws {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let secrets = MemorySecretStore()
        let artwork = makeArtwork(key: nil, stub, secrets: secrets)
        #expect(await artwork.poster(for: show)?.source == .frame)

        #expect(await artwork.saveKey("  k3y\n") == nil)
        #expect(artwork.hasKey)
        #expect(try secrets.read() == "k3y")
        #expect(artwork.generation == 1)
        #expect(stub.paths.first == "/3/authentication")
        #expect(await artwork.poster(for: show)?.source == .tmdb)
    }

    @Test func aKeyTMDBRejectsIsntSaved() async {
        let stub = doctorWhoTMDB(keyAccepted: Box(false))
        let secrets = MemorySecretStore()
        let artwork = makeArtwork(key: nil, stub, secrets: secrets)

        #expect(await artwork.saveKey("wrong")?.code == .tmdbKeyRejected)
        #expect(!artwork.hasKey)
        #expect(!secrets.exists())
        #expect(artwork.generation == 0)
    }

    @Test func removingTheKeyKeepsWhatTMDBGave() async throws {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let secrets = MemorySecretStore("k3y")
        let artwork = makeArtwork(key: nil, stub, secrets: secrets)
        #expect(await artwork.poster(for: show)?.source == .tmdb)

        #expect(artwork.removeKey() == nil)
        #expect(!artwork.hasKey)
        #expect(!secrets.exists())
        #expect(await artwork.poster(for: show)?.source == .tmdb)
        #expect(await artwork.still(for: show.presentEpisodes[1])?.source == .frame)
        #expect(stub.paths.count == 2)   // nothing more asked of TMDB
    }

    @Test func refreshAllStartsAgain() async {
        let show = makeShow()
        let stub = doctorWhoTMDB()
        let artwork = makeArtwork(key: "k3y", stub)
        #expect(await artwork.poster(for: show)?.source == .tmdb)
        #expect(await artwork.cacheSize() > 0)

        artwork.refreshAll()
        #expect(show.tmdbID == nil && show.tmdbSearchedAt == nil)
        #expect(await artwork.cacheSize() == 0)
        #expect(artwork.generation == 1)

        #expect(await artwork.poster(for: show)?.source == .tmdb)
        #expect(searches(stub) == 2)
    }
}

@Suite
struct ArtworkCacheTests {
    private func makeCache() -> ArtworkCache {
        ArtworkCache(root: URL.temporaryDirectory.appending(path: "BingeCacheTests-\(UUID().uuidString)"))
    }

    @Test func savesReadsMeasuresAndClears() throws {
        let cache = makeCache()
        defer { try? cache.clear() }
        let picture = testJPEG(width: 40, height: 60)

        #expect(cache.read(.poster, id: "office", source: .tmdb) == nil)
        #expect(cache.size() == 0)
        try cache.write(picture, .poster, id: "office", source: .tmdb)
        #expect(cache.read(.poster, id: "office", source: .tmdb) == picture)
        #expect(cache.read(.poster, id: "office", source: .frame) == nil)
        #expect(cache.read(.still, id: "office", source: .tmdb) == nil)
        #expect(cache.size() == Int64(picture.count))

        try cache.clear()
        #expect(cache.read(.poster, id: "office", source: .tmdb) == nil)
        #expect(cache.size() == 0)
        try cache.clear()   // already empty: fine
    }

    @Test func fileNamesDontContainPaths() {
        let cache = makeCache()
        let url = cache.fileURL(.still, id: "/Volumes/TV/The Office/S01E01.mkv", source: .frame)
        #expect(url.lastPathComponent.wholeMatch(of: /[0-9a-f]{16}-frame\.jpg/) != nil)
        #expect(url.deletingLastPathComponent().lastPathComponent == "Stills")
        #expect(ArtworkCache.hashedName("a") == ArtworkCache.hashedName("a"))
        #expect(ArtworkCache.hashedName("a") != ArtworkCache.hashedName("b"))
    }

    @Test func shrinksBigStills() throws {
        let big = testJPEG(width: 1920, height: 1080)
        let small = try #require(ImageData.downscaled(big, maxPixels: 640))
        let size = try #require(ImageData.pixelSize(small))
        #expect(size.width == 640 && size.height == 360)
    }
}

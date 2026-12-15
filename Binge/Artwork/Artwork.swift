//
//  Artwork.swift
//  Binge
//
//  Finds a picture for each show (a poster) and each episode (a still).
//  A poster named in the show's binge.json comes first. Otherwise, for each
//  one, in order:
//
//    1. already in memory this session;
//    2. saved from TMDB earlier (ArtworkCache);
//    3. from TMDB, if a key is saved in Settings → Artwork and TMDB is
//       working: the show is searched once (TMDBMatcher picks the result,
//       remembered on the Show), its poster downloaded, and each season's
//       stills looked up once per session;
//    4. a frame grabbed from the file earlier;
//    5. a frame grabbed now (FrameGrabber): for a poster, from the show's
//       first episode, a third of the way in; for a still, a fifth of the
//       way into the episode.
//
//  When TMDB fails, the problem shows in Settings → Artwork (and the log),
//  frames are used meanwhile, and TMDB is tried again 5 minutes later, or
//  straight away once you save a different key. Nothing here pops up an
//  error sheet: artwork is never worth interrupting you for.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import Observation
import SwiftData

/// A picture and where it came from. Frame-grab posters get the show's name
/// on top, because a random frame doesn't say which show it is.
struct ArtworkImage {
    let image: PlatformImage
    let source: ArtworkCache.Source
}

/// Pictures already shown this session. Holds about 200 MB; past that the
/// system drops some, and they come back from the saved copies on disk.
@MainActor
private struct ArtworkMemory {
    private final class Entry {
        let image: ArtworkImage
        init(_ image: ArtworkImage) { self.image = image }
    }
    private let cache = NSCache<NSString, Entry>()

    init() { cache.totalCostLimit = 200_000_000 }

    subscript(slot: String) -> ArtworkImage? {
        get { cache.object(forKey: slot as NSString)?.image }
        nonmutating set {
            guard let newValue else { return cache.removeObject(forKey: slot as NSString) }
            let size = newValue.image.size
            cache.setObject(Entry(newValue), forKey: slot as NSString, cost: Int(size.width * size.height * 4))
        }
    }

    func removeAll() { cache.removeAllObjects() }
}

@MainActor
@Observable
final class Artwork {
    /// Changes when a key is saved or removed or the cache is cleared, so the
    /// views showing artwork ask again.
    private(set) var generation = 0
    /// The latest TMDB, Keychain or disk problem, for Settings → Artwork.
    private(set) var lastProblem: BingeError?
    /// Whether a TMDB key is saved. Checked without reading the key.
    private(set) var hasKey: Bool

    /// How long TMDB is left alone after it fails.
    @ObservationIgnored var retryDelay: Duration = .seconds(5 * 60)

    @ObservationIgnored let cache: ArtworkCache
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let secrets: SecretStore
    @ObservationIgnored private let frames: FrameGrabbing
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let endpoints: TMDBEndpoints

    private enum KeyState {
        case notRead
        case none
        case key(String)
        /// The Keychain wouldn't give it up, or TMDB rejected it: don't use
        /// TMDB until a key is saved again.
        case unusable
    }
    @ObservationIgnored private var keyState: KeyState = .notRead
    /// The one Keychain read in progress, shared by every picture waiting on it.
    @ObservationIgnored private var keyRead: Task<Result<String?, Error>, Never>?
    @ObservationIgnored private var tmdbPausedUntil: ContinuousClock.Instant?

    @ObservationIgnored private let memory = ArtworkMemory()
    @ObservationIgnored private var loading: [String: Task<LoadResult, Never>] = [:]
    /// Who's waiting for each picture, so one nobody can see any more isn't grabbed.
    @ObservationIgnored private var wanted: [String: Set<UUID>] = [:]
    /// Files no frame could be grabbed from, and when. They're left alone for
    /// `retryDelay`, so a bad file isn't tried each time it scrolls into view.
    @ObservationIgnored private var frameFailures: [String: ContinuousClock.Instant] = [:]
    /// How long a card has to stay on screen before a frame is grabbed for
    /// it, so flying past doesn't start VLC for everything on the way.
    @ObservationIgnored var settleDelay: Duration = .milliseconds(250)
    @ObservationIgnored private var searches: [String: Task<TMDBShow?, Error>] = [:]
    @ObservationIgnored private var seasons: [String: Task<[Int: String], Error>] = [:]

    init(library: Library, errors: ErrorCenter, cache: ArtworkCache, secrets: SecretStore,
         frames: FrameGrabbing, session: URLSession = .shared, endpoints: TMDBEndpoints = .current) {
        self.library = library
        self.errors = errors
        self.cache = cache
        self.secrets = secrets
        self.frames = frames
        self.session = session
        self.endpoints = endpoints
        self.hasKey = secrets.exists()
    }

    // MARK: - Pictures

    /// The show's poster, or nil when there's nothing to show yet.
    func poster(for show: Show) async -> ArtworkImage? {
        if let own = await seriesFilePoster(for: show) { return own }
        let id = show.key
        return await load(.poster, id: id, tmdb: { client in
            guard let match = try await self.match(for: show, client: client),
                  let path = match.posterPath else { return nil }
            return try await client.image(path, size: "w500")
        }, frame: {
            // The first episode you can play, a third of the way in.
            if let file = self.library.card(for: show).posterFile, self.library.status(of: file.folderPath).isReachable {
                return (URL(fileURLWithPath: file.path), 0.33)
            }
            let episodes = show.presentEpisodes.filter { self.library.isPlayable($0) }
            let first = episodes.first { ($0.season ?? 0) > 0 } ?? episodes.first
            return first.map { ($0.url, 0.33) }
        })
    }

    /// The poster if it's already in memory, without waiting.
    func rememberedPoster(for show: Show) -> ArtworkImage? {
        if let path = show.posterPath, let own = memory[Self.slot(.poster, path)] { return own }
        return memory[Self.slot(.poster, show.key)]
    }

    /// The still if it's already in memory, without waiting.
    func rememberedStill(for episode: Episode) -> ArtworkImage? {
        memory[Self.slot(.still, episode.fingerprint ?? episode.path)]
    }

    private static func slot(_ kind: ArtworkCache.Kind, _ id: String) -> String { "\(kind.rawValue)|\(id)" }

    /// The picture the show's binge.json names, or the copy saved from it
    /// while its folder isn't connected.
    private func seriesFilePoster(for show: Show) async -> ArtworkImage? {
        guard let path = show.posterPath else { return nil }
        let id = path
        let slot = Self.slot(.poster, id)
        guard library.isPlayable(library.card(for: show)) else {
            if let hit = memory[slot] { return hit }
            let saved = await read(.poster, id: id, source: .seriesFile)
            memory[slot] = saved
            return saved
        }
        let maxPixels = 750
        let data = await Task.detached { () -> Data? in
            guard let original = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
            return ImageData.downscaled(original, maxPixels: maxPixels)
        }.value
        guard let data, let image = await Self.decode(data) else {
            memory[slot] = nil
            return nil
        }
        await write(data, .poster, id: id, source: .seriesFile)
        let result = ArtworkImage(image: image, source: .seriesFile)
        memory[slot] = result
        return result
    }

    /// The episode's still, or nil when there's nothing to show yet.
    func still(for episode: Episode) async -> ArtworkImage? {
        let id = episode.fingerprint ?? episode.path
        let tmdb: TMDBStep?
        if let show = episode.show, !show.isMovie, let season = episode.season, let number = episode.number {
            tmdb = { client in
                guard let match = try await self.match(for: show, client: client) else { return nil }
                let stills = try await self.stills(showID: match.id, season: season, client: client)
                guard let path = stills[number] else { return nil }
                let original = try await client.image(path, size: "original")
                let maxPixels = Int(FrameGrabber.width)
                return await Task.detached { ImageData.downscaled(original, maxPixels: maxPixels) }.value
            }
        } else {
            tmdb = nil   // Unsorted: TMDB can't know what it is. Movies have no stills.
        }
        return await load(.still, id: id, tmdb: tmdb, frame: {
            self.library.isPlayable(episode) ? (episode.url, 0.2) : nil
        })
    }

    // MARK: - Settings → Artwork

    /// Checks the key with TMDB and, if it's good, saves it in the Keychain.
    /// Returns the problem if there was one (and the key isn't saved).
    func saveKey(_ rawKey: String) async -> BingeError? {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        do {
            try await client(key).checkKey()
        } catch let error as TMDBError {
            return error.bingeError
        } catch {
            return BingeError(.tmdbUnreachable, detail: "\(error)")
        }
        do {
            try secrets.save(key)
        } catch {
            let problem = BingeError(.keychainSaveFailed, detail: "\(error)")
            errors.log(problem)
            return problem
        }
        keyState = .key(key)
        keyRead = nil
        hasKey = true
        tmdbPausedUntil = nil
        lastProblem = nil
        generation += 1
        return nil
    }

    /// Deletes the key. Artwork already saved from TMDB stays.
    func removeKey() -> BingeError? {
        do {
            try secrets.delete()
        } catch {
            return BingeError(.keychainSaveFailed, detail: "\(error)")
        }
        keyState = .none
        hasKey = false
        lastProblem = nil
        generation += 1
        return nil
    }

    /// Forgets every saved picture and TMDB match, so everything is fetched again.
    func refreshAll() {
        do {
            try cache.clear()
        } catch {
            note(BingeError(.artworkSaveFailed, detail: "Clearing \(cache.root.path): \(error)"))
        }
        let shows = (try? library.context.fetch(FetchDescriptor<Show>())) ?? []
        for show in shows {
            show.tmdbID = nil
            show.tmdbPosterPath = nil
            show.tmdbSearchedAt = nil
        }
        try? library.context.save()
        memory.removeAll()
        frameFailures.removeAll()
        seasons.removeAll()
        searches.removeAll()
        tmdbPausedUntil = nil
        if case .unusable = keyState { keyState = .notRead }
        lastProblem = nil
        generation += 1
    }

    /// Bytes of saved artwork.
    func cacheSize() async -> Int64 {
        let cache = cache
        return await Task.detached { cache.size() }.value
    }

    // MARK: - Loading one picture

    private typealias TMDBStep = @MainActor (TMDBClient) async throws -> Data?
    /// The file to grab a frame from and how far in, or nil if there's none to play.
    private typealias FrameStep = @MainActor () -> (url: URL, position: Float)?

    private enum LoadResult {
        case done(ArtworkImage?)
        /// Everyone who wanted it had scrolled past before its frame was grabbed.
        case skipped
    }

    private func load(_ kind: ArtworkCache.Kind, id: String, tmdb: TMDBStep?, frame: @escaping FrameStep) async -> ArtworkImage? {
        let slot = Self.slot(kind, id)
        let client = tmdb == nil ? nil : await usableClient()
        // A remembered frame is fine unless TMDB could do better now.
        if let hit = memory[slot], hit.source == .tmdb || client == nil { return hit }

        let waiter = UUID()
        wanted[slot, default: []].insert(waiter)
        defer { stopWanting(slot, waiter) }
        while true {
            let task = loading[slot] ?? startLoading(kind, id: id, slot: slot, client: client, tmdb: tmdb, frame: frame)
            let result = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                Task { @MainActor in self.stopWanting(slot, waiter) }
            }
            if case .done(let image) = result { return image }
            // Skipped just as this card came back into view: ask again.
            if Task.isCancelled { return nil }
        }
    }

    private func stopWanting(_ slot: String, _ waiter: UUID) {
        wanted[slot]?.remove(waiter)
        if wanted[slot]?.isEmpty == true { wanted[slot] = nil }
    }

    /// Starts the one load everyone asking for this picture shares.
    private func startLoading(_ kind: ArtworkCache.Kind, id: String, slot: String, client: TMDBClient?,
                              tmdb: TMDBStep?, frame: @escaping FrameStep) -> Task<LoadResult, Never> {
        var tmdbNow: (@MainActor () async throws -> Data?)?
        if let tmdb, let client { tmdbNow = { try await tmdb(client) } }
        let task = Task {
            let result = await self.fetch(kind, id: id, slot: slot, tmdb: tmdbNow, frame: frame)
            self.loading[slot] = nil
            if case .done(let image?) = result { self.memory[slot] = image }
            return result
        }
        loading[slot] = task
        return task
    }

    private func fetch(_ kind: ArtworkCache.Kind, id: String, slot: String,
                       tmdb: (@MainActor () async throws -> Data?)?, frame: FrameStep) async -> LoadResult {
        if let saved = await read(kind, id: id, source: .tmdb) { return .done(saved) }

        if let tmdb {
            do {
                let data = try await tmdb()
                tmdbWorked()
                if let data, let image = await Self.decode(data) {
                    await write(data, kind, id: id, source: .tmdb)
                    return .done(ArtworkImage(image: image, source: .tmdb))
                }
            } catch let error as TMDBError {
                tmdbFailed(error)
            } catch {
                tmdbFailed(.unexpectedReply("\(error)"))
            }
        }

        if let saved = await read(kind, id: id, source: .frame) { return .done(saved) }
        if let failed = frameFailures[slot], ContinuousClock.now - failed < retryDelay { return .done(nil) }
        try? await Task.sleep(for: settleDelay)
        guard wanted[slot] != nil else { return .skipped }
        guard let (url, position) = frame() else { return .done(nil) }
        let data = await frames.grab(url, at: position, isWanted: { self.wanted[slot] != nil })
        if let data, let image = await Self.decode(data) {
            await write(data, kind, id: id, source: .frame)
            frameFailures[slot] = nil
            return .done(ArtworkImage(image: image, source: .frame))
        }
        guard wanted[slot] != nil else { return .skipped }
        frameFailures[slot] = .now
        return .done(nil)
    }

    /// Unpacks a picture off the main thread.
    private static func decode(_ data: Data) async -> PlatformImage? {
        await Task.detached { ImageData.decoded(data) }.value.map(PlatformImage.make)
    }

    private func read(_ kind: ArtworkCache.Kind, id: String, source: ArtworkCache.Source) async -> ArtworkImage? {
        let cache = cache
        let decoded = await Task.detached {
            cache.read(kind, id: id, source: source).flatMap { ImageData.decoded($0) }
        }.value
        return decoded.map { ArtworkImage(image: .make($0), source: source) }
    }

    private func write(_ data: Data, _ kind: ArtworkCache.Kind, id: String, source: ArtworkCache.Source) async {
        let cache = cache
        let failure: String? = await Task.detached {
            do {
                try cache.write(data, kind, id: id, source: source)
                return nil
            } catch {
                return "\(cache.fileURL(kind, id: id, source: source).path): \(error)"
            }
        }.value
        if let failure { note(BingeError(.artworkSaveFailed, detail: failure)) }
    }

    // MARK: - TMDB

    /// A client for the saved key, or nil when TMDB shouldn't be used right
    /// now: no key, the Keychain refused, the key was rejected, or TMDB
    /// failed less than `retryDelay` ago. Reads the key the first time.
    private func usableClient() async -> TMDBClient? {
        guard hasKey else { return nil }
        if let pausedUntil = tmdbPausedUntil {
            guard ContinuousClock.now >= pausedUntil else { return nil }
            tmdbPausedUntil = nil
        }
        switch keyState {
        case .key(let key):
            return client(key)
        case .none, .unusable:
            return nil
        case .notRead:
            // The Keychain may ask you first, which would block the main thread.
            if keyRead == nil {
                let secrets = secrets
                keyRead = Task.detached { Result { try secrets.read() } }
            }
            let result = await keyRead!.value
            keyRead = nil
            guard case .notRead = keyState else { return await usableClient() }   // another caller got there first
            switch result {
            case .success(let key?) where !key.isEmpty:
                keyState = .key(key)
                return client(key)
            case .success:
                keyState = .none
                hasKey = false
            case .failure(let error):
                keyState = .unusable
                note(BingeError(.keychainReadFailed, detail: "\(error)"))
            }
            return nil
        }
    }

    private func client(_ key: String) -> TMDBClient {
        TMDBClient(credential: key, endpoints: endpoints, session: session)
    }

    private func tmdbFailed(_ error: TMDBError) {
        if case .keyRejected = error {
            keyState = .unusable
        } else {
            tmdbPausedUntil = ContinuousClock.now + retryDelay
        }
        note(error.bingeError)
    }

    /// TMDB answered, so an earlier TMDB problem is over.
    private func tmdbWorked() {
        guard let code = lastProblem?.code,
              [.tmdbKeyRejected, .tmdbUnreachable, .tmdbUnexpectedReply].contains(code) else { return }
        lastProblem = nil
    }

    /// The show's TMDB entry, searching once and remembering the answer.
    private func match(for show: Show, client: TMDBClient) async throws -> (id: Int, posterPath: String?)? {
        if let id = show.tmdbID { return (id, show.tmdbPosterPath) }
        if show.tmdbSearchedAt != nil { return nil }   // searched before: no match

        let key = show.key
        let task: Task<TMDBShow?, Error>
        if let running = searches[key] {
            task = running
        } else {
            let terms = TMDBMatcher.searchTerms(title: show.title)
            let year = show.year
            let isMovie = show.isMovie
            task = Task {
                let results = isMovie ? try await client.searchMovies(terms.query) : try await client.searchShows(terms.query)
                return TMDBMatcher.best(results, query: terms.query, year: year, country: terms.country)
            }
            searches[key] = task
        }
        let found: TMDBShow?
        do {
            found = try await task.value
            searches[key] = nil
        } catch {
            searches[key] = nil
            throw error
        }
        if show.tmdbSearchedAt == nil {
            show.tmdbID = found?.id
            show.tmdbPosterPath = found?.posterPath
            show.tmdbSearchedAt = .now
            try? library.context.save()   // if it fails, Binge just searches again next time
        }
        return found.map { ($0.id, $0.posterPath) }
    }

    /// A season's stills, looked up once per session.
    private func stills(showID: Int, season: Int, client: TMDBClient) async throws -> [Int: String] {
        let key = "\(showID)/\(season)"
        let task: Task<[Int: String], Error>
        if let running = seasons[key] {
            task = running
        } else {
            task = Task { try await client.stills(showID: showID, season: season) }
            seasons[key] = task
        }
        do {
            return try await task.value
        } catch {
            seasons[key] = nil   // try again next time
            throw error
        }
    }

    /// Shows a problem in Settings → Artwork and logs it (once per code
    /// until something changes, so an offline evening doesn't fill the log).
    private func note(_ problem: BingeError) {
        if lastProblem?.code != problem.code { errors.log(problem) }
        lastProblem = problem
    }
}

//
//  Library.swift
//  Binge
//
//  Keeps the stored library in step with the files: adds and removes library
//  folders, rescans them, and turns what the scanner found into Shows and
//  Episodes.
//
//  The rules that protect watch progress:
//  • A folder that isn't there (NAS off, share unmounted) is marked offline
//    and nothing in it changes. Its shows stay, shown as unavailable.
//  • A folder that's suddenly empty but had episodes is treated as offline
//    too: far more likely a share that mounted wrong than a clear-out.
//  • A file that's gone is marked missing, never deleted, so its record
//    (and progress) comes back if the file does.
//  • A new path whose fingerprint matches a gone file is that file renamed or
//    moved: the existing record moves with it. All folders are scanned before
//    any results are applied, so moves between library folders work too.
//

#if os(macOS)
import AppKit
#endif
import Foundation
import Observation
import SwiftData

/// How a library folder is doing. Worked out by each scan, not saved.
enum FolderStatus: Equatable {
    case notScanned
    case scanning
    case online(videoCount: Int, unreadableCount: Int)
    /// `looksEmpty`: the folder is there but empty when it used to have episodes.
    case offline(looksEmpty: Bool)
    case notReadable(String)
    case failed(String)
    /// iPad: iPadOS no longer lets Binge into the folder; it has to be added again.
    case accessLost

    /// Whether files in the folder can be played. Unknown counts as yes, so
    /// the library isn't greyed out while the launch scan runs.
    var isReachable: Bool {
        switch self {
        case .offline, .notReadable, .accessLost: false
        default: true
        }
    }

    /// The error code to show beside the folder, if it has a problem.
    var errorCode: ErrorCode? {
        switch self {
        case .offline: .folderOffline
        case .notReadable: .folderNotReadable
        case .failed: .scanFailed
        case .accessLost: .folderAccessLost
        case .online(_, let unreadable) where unreadable > 0: .filesUnreadable
        default: nil
        }
    }
}

@MainActor
@Observable
final class Library {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    /// Each folder's status by path.
    private(set) var statuses: [String: FolderStatus] = [:]
    private(set) var isScanning = false
    /// The binge.json files the last scans found.
    private var seriesFiles = SeriesFileIndex()

    @ObservationIgnored private let errors: ErrorCenter
    /// Set when a rescan is asked for while one is running; it runs again after.
    @ObservationIgnored private var scanAgain = false
    @ObservationIgnored private var volumeObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var didLaunchScan = false
    /// iPad: folders whose saved permission couldn't be reopened. They aren't
    /// scanned (that would only fail) until they're added again.
    @ObservationIgnored private var lostAccess: Set<String> = []

    init(container: ModelContainer, errors: ErrorCenter) {
        self.container = container
        self.errors = errors
        watchVolumes()
    }

    func status(of folderPath: String) -> FolderStatus {
        statuses[folderPath] ?? .notScanned
    }

    /// Whether the episode's file should be there to play.
    func isPlayable(_ episode: Episode) -> Bool {
        !episode.isMissing && status(of: episode.folderPath).isReachable
    }

    // MARK: - Poster cards

    /// Goes up when the cards have something new to say, so they're drawn again.
    private var cardsVersion = 0
    @ObservationIgnored private var cards: [PersistentIdentifier: ShowCardInfo]?

    /// What a show's poster card says, worked out once and kept until the
    /// library or your progress changes.
    func card(for show: Show) -> ShowCardInfo {
        _ = cardsVersion   // so the view asking is drawn again when it changes
        let id = show.persistentModelID
        if let info = cards?[id] { return info }
        // The first one asked for: do them all. Later, just the one that changed.
        if cards == nil { cards = ShowCardInfo.all(in: context) }
        if let info = cards?[id] { return info }
        let info = ShowCardInfo(show: show)
        cards?[id] = info
        return info
    }

    /// Whether any of the show's files can be played.
    func isPlayable(_ card: ShowCardInfo) -> Bool {
        card.folderPaths.contains { status(of: $0).isReachable }
    }

    /// Call after changing episodes: forgets what these shows' cards say, or every show's.
    func cardsChanged(for shows: [Show]? = nil) {
        if let shows {
            for show in shows { cards?[show.persistentModelID] = nil }
        } else {
            cards = nil
        }
        cardsVersion += 1
    }

    /// Binge.json files that can't be used, or only in part, and why (BG-207).
    var seriesFileProblems: [SeriesFileProblem] {
        seriesFiles.all.compactMap { file in
            switch file.result {
            case .failure(let problem):
                SeriesFileProblem(path: file.path, message: problem.message, isPartial: false)
            case .success(.catalog(let catalog)):
                catalog.problemMessage.map { SeriesFileProblem(path: file.path, message: $0, isPartial: true) }
            case .success(.series):
                nil
            }
        }
    }

    // MARK: - Library folders

    /// Adds a folder and scans it. Library folders inside it become part of it,
    /// keeping everything in them. Reports BG-203 if it's already covered.
    @discardableResult
    func addFolder(_ url: URL) async -> Bool {
        let path = LibraryPath.normalized(url)
        if lostAccess.contains(path) {
            // Picked again after its permission was lost: it's back.
            lostAccess.remove(path)
            await rescan()
            return true
        }
        if let clash = fetch(LibraryFolder.self).first(where: { $0.path == path || LibraryPath.isInside(path, $0.path) }) {
            errors.report(.folderOverlaps, detail: "You picked: \(path)\nAlready in the library: \(clash.path)")
            #if os(iOS)
            if clash.path != path { FolderAccess.forget(path) }
            #endif
            return false
        }
        context.insert(LibraryFolder(path: path))
        absorbFolders(inside: path)
        save()
        await rescan()
        return true
    }

    /// Hands the episodes of library folders inside `path` over to it, and
    /// drops those folders.
    private func absorbFolders(inside path: String) {
        let inner = fetch(LibraryFolder.self).filter { LibraryPath.isInside($0.path, path) }
        guard !inner.isEmpty else { return }
        let innerPaths = Set(inner.map(\.path))
        for episode in fetch(Episode.self) where innerPaths.contains(episode.folderPath) { episode.folderPath = path }
        for folder in inner {
            statuses[folder.path] = nil
            lostAccess.remove(folder.path)
            #if os(iOS)
            FolderAccess.forget(folder.path)
            #endif
            context.delete(folder)
        }
    }

    /// Removes a folder from the library. Its episodes are kept as missing, so
    /// adding the folder back later restores them with their progress.
    func removeFolder(_ folder: LibraryFolder) {
        for episode in fetch(Episode.self) where episode.folderPath == folder.path {
            episode.isMissing = true
        }
        statuses[folder.path] = nil
        seriesFiles.replace(inFolders: [folder.path], with: [])
        lostAccess.remove(folder.path)
        #if os(iOS)
        FolderAccess.forget(folder.path)
        #endif
        context.delete(folder)
        deleteEmptyShows()
        save()
    }

    /// Asks Finder to mount the NAS share a folder lives on. Finder uses the
    /// password saved in the keychain, or asks for one. When the share mounts,
    /// the volume watcher rescans.
    func connect(_ folder: LibraryFolder) {
        #if os(macOS)
        guard let address = folder.remountURL, let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
        #endif
    }

    /// Moves a library folder, with its episodes and their progress, to a new
    /// path: on the iPad, a NAS share that Files mounted under a new name.
    /// Does nothing if a library folder already has the new path.
    func relocateFolder(from oldPath: String, to newPath: String) {
        let folders = fetch(LibraryFolder.self)
        guard oldPath != newPath,
              let folder = folders.first(where: { $0.path == oldPath }),
              !folders.contains(where: { $0.path == newPath }) else { return }
        for episode in fetch(Episode.self) where episode.folderPath == oldPath {
            episode.path = newPath + "/" + LibraryPath.relative(episode.path, to: oldPath)
            episode.folderPath = newPath
        }
        folder.path = newPath
        if let status = statuses.removeValue(forKey: oldPath) { statuses[newPath] = status }
        if lostAccess.remove(oldPath) != nil { lostAccess.insert(newPath) }
        save()
    }

    // MARK: - Scanning

    /// The automatic scan when Binge opens. Runs once per launch, and never
    /// while unit tests are running.
    func scanOnLaunch() async {
        guard !didLaunchScan, !AppInfo.isRunningTests else { return }
        didLaunchScan = true
        #if os(iOS)
        await reopenFolders()
        #endif
        await rescan()
    }

    /// Rescans, but only once the launch scan has run (the iPad calls this
    /// each time Binge comes back to the front).
    func rescanIfLaunched() async {
        guard didLaunchScan else { return }
        await rescan()
    }

    /// Rescans every library folder. Safe to call while a scan is running:
    /// another full scan follows the current one.
    func rescan() async {
        guard !isScanning else {
            scanAgain = true
            return
        }
        isScanning = true
        defer { isScanning = false }
        repeat {
            scanAgain = false
            await scanAllFolders()
        } while scanAgain
    }

    #if os(iOS)
    /// Reopens the saved permission for every library folder (FolderAccess).
    private func reopenFolders() async {
        let paths = fetch(LibraryFolder.self).map(\.path)
        guard !paths.isEmpty else { return }
        let restored = await Task.detached(priority: .userInitiated) {
            FolderAccess.restoreAll(libraryPaths: paths)
        }.value
        for move in restored.moved { relocateFolder(from: move.from, to: move.to) }
        lostAccess = Set(restored.lost)
        for path in restored.lost { statuses[path] = .accessLost }
    }
    #endif

    private func scanAllFolders() async {
        let folderPaths = fetch(LibraryFolder.self).map(\.path).filter { !lostAccess.contains($0) }
        guard !folderPaths.isEmpty else { return }

        var known: [String: KnownFile] = [:]
        for episode in fetch(Episode.self) {
            known[episode.path] = KnownFile(size: episode.fileSize, modifiedAt: episode.modifiedAt,
                                            fingerprint: episode.fingerprint)
        }
        for path in folderPaths { statuses[path] = .scanning }

        // All folders at once, so a slow NAS doesn't hold up a local drive.
        let results = await withTaskGroup(of: (String, FolderScanResult).self) { group in
            for path in folderPaths {
                group.addTask { (path, await LibraryScanner.scan(folderPath: path, known: known)) }
            }
            var collected: [String: FolderScanResult] = [:]
            for await (path, result) in group { collected[path] = result }
            return collected
        }
        apply(results)
    }

    /// Turns scan results into library changes. Internal so tests can feed it directly.
    func apply(_ results: [String: FolderScanResult]) {
        let folders = Dictionary(fetch(LibraryFolder.self).map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let allEpisodes = fetch(Episode.self)
        var byPath = Dictionary(allEpisodes.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })

        // 1. Folder statuses, and the files from folders that scanned properly.
        var scannedFolders: [String] = []
        var emptiedFolders: [String] = []
        var files: [ScannedFile] = []
        var foundSeriesFiles: [ScannedSeriesFile] = []
        for (path, result) in results {
            guard let folder = folders[path] else { continue }   // removed mid-scan
            switch result {
            case .scanned(let found, let unreadable, let remountURL, let series):
                let hadEpisodes = allEpisodes.contains { $0.folderPath == path && !$0.isMissing }
                if found.isEmpty && hadEpisodes {
                    statuses[path] = .offline(looksEmpty: true)
                    emptiedFolders.append(path)
                    continue
                }
                statuses[path] = .online(videoCount: found.count, unreadableCount: unreadable.count)
                if let remountURL { folder.remountURL = remountURL }
                folder.lastScanAt = .now
                scannedFolders.append(path)
                files += found
                foundSeriesFiles += series
            case .offline:
                statuses[path] = .offline(looksEmpty: false)
            case .notReadable(let message):
                statuses[path] = .notReadable(message)
            case .failed(let message):
                statuses[path] = .failed(message)
            }
        }
        seriesFiles.replace(inFolders: scannedFolders, with: foundSeriesFiles)
        files.removeAll { seriesFiles.ignores($0.path) }
        let seen = Set(files.map(\.path))
        func inScannedFolder(_ path: String) -> Bool {
            scannedFolders.contains { LibraryPath.isInside(path, $0) }
        }

        // 2. Records whose files have gone, by fingerprint: a new file with
        //    the same fingerprint is one of these renamed or moved. Episodes
        //    in an emptied folder count too (everything moved out of it), but
        //    unmatched ones there are left alone rather than marked missing.
        var gone: [String: [Episode]] = [:]
        for episode in allEpisodes where !seen.contains(episode.path) {
            guard let fingerprint = episode.fingerprint else { continue }
            let inEmptiedFolder = emptiedFolders.contains { LibraryPath.isInside(episode.path, $0) }
            if episode.isMissing || inScannedFolder(episode.path) || inEmptiedFolder {
                gone[fingerprint, default: []].append(episode)
            }
        }

        // 3. Match every file found to a record: same path, same contents, or new.
        var shows = ShowIndex(fetch(Show.self), context: context)
        for file in files {
            let episode: Episode
            if let existing = byPath[file.path] {
                episode = existing
            } else if let fingerprint = file.fingerprint, let moved = gone[fingerprint]?.popLast() {
                byPath[moved.path] = nil
                moved.path = file.path
                byPath[file.path] = moved
                episode = moved
            } else {
                episode = Episode(path: file.path, folderPath: file.folderPath, fileSize: file.size,
                                  modifiedAt: file.modifiedAt, fingerprint: file.fingerprint)
                context.insert(episode)
                byPath[file.path] = episode
            }
            update(episode, from: file, shows: &shows)
        }
        shows.setCategories()
        clearOldSeriesDetails(inFolders: scannedFolders, described: shows.described)

        // 4. Anything in a scanned folder that wasn't found is missing.
        for episode in allEpisodes where !episode.isMissing && !seen.contains(episode.path) && inScannedFolder(episode.path) {
            episode.isMissing = true
        }

        numberExtras()
        deleteEmptyShows()
        save()
    }

    private func update(_ episode: Episode, from file: ScannedFile, shows: inout ShowIndex) {
        if episode.folderPath != file.folderPath { episode.folderPath = file.folderPath }
        if episode.fileSize != file.size { episode.fileSize = file.size }
        if episode.modifiedAt != file.modifiedAt { episode.modifiedAt = file.modifiedAt }
        if let fingerprint = file.fingerprint, episode.fingerprint != fingerprint { episode.fingerprint = fingerprint }
        if episode.isMissing { episode.isMissing = false }
        applyParse(to: episode, relativePath: file.relativePath, folderPath: file.folderPath, shows: &shows)
    }

    /// Sets show, season, episode and title from the show's binge.json if it
    /// has one, else from the file's path (or clears them, putting the file
    /// in Unsorted). Hand-set episodes only take the summary and air date.
    private func applyParse(to episode: Episode, relativePath: String, folderPath: String, shows: inout ShowIndex) {
        let folderName = (folderPath as NSString).lastPathComponent
        let details = seriesFiles.details(for: episode.path, libraryFolder: folderPath)
        // The binge.json is broken, perhaps half-written. Keep what we had
        // rather than flip to the file names and back.
        if details.isBroken && episode.show != nil { return }

        // Inside a series' folder it's an episode, whatever the folders above say.
        var parsed = details.series == nil ? LibraryNames.parse(relativePath, libraryFolderName: folderName)
            : EpisodeParser.parse(relativePath, libraryFolderName: folderName)
        let entry = details.series.flatMap { file in
            file.entry(forFile: episode.path)
                ?? parsed.flatMap { $0.isExtra ? nil : file.entry(season: $0.season, episode: $0.episode) }
        }
        if episode.overview != entry?.overview { episode.overview = entry?.overview }
        if episode.airDate != entry?.airDate { episode.airDate = entry?.airDate }
        guard !episode.isManual else { return }

        if let series = details.series {
            if let entry {
                parsed = ParsedEpisode(showTitle: series.title, showYear: series.year, season: entry.season,
                                       episode: entry.episode, lastEpisode: entry.lastEpisode,
                                       episodeTitle: entry.title ?? parsed?.episodeTitle)
            } else {
                parsed?.showTitle = series.title
                parsed?.showYear = series.year
            }
        } else if let (movie, role) = details.movie {
            parsed = ParsedEpisode(showTitle: movie.title, showYear: movie.year, season: 1, episode: 1, isMovie: true)
            switch role {
            case .part(let number):
                parsed?.episode = number
            case .extra:
                parsed?.season = 0
                parsed?.isExtra = true
                parsed?.episodeTitle = EpisodeTitle.extra((episode.fileName as NSString).deletingPathExtension,
                                                          showTitle: movie.title)
            }
        }
        let show = parsed.map { shows.show(title: $0.showTitle, year: $0.showYear, isMovie: $0.isMovie) }
        if let show {
            if let series = details.series {
                apply(series, to: show)
            } else if let movie = details.movie?.movie, let path = details.path {
                apply(movie, from: path, to: show)
            }
            let folderCategory = MediaCategory.fromFolders(relativePath, libraryFolderName: folderName)
            shows.note(show, category: details.category, folderCategory: folderCategory, path: episode.path,
                       isDescribed: details.path != nil)
        }
        if episode.show !== show { episode.show = show }
        if episode.season != parsed?.season { episode.season = parsed?.season }
        // An extra keeps its number until numberExtras sorts them all.
        if parsed?.isExtra != true, episode.number != parsed?.episode { episode.number = parsed?.episode }
        if episode.lastNumber != parsed?.lastEpisode { episode.lastNumber = parsed?.lastEpisode }
        if episode.title != parsed?.episodeTitle { episode.title = parsed?.episodeTitle }
    }

    /// Numbers each show's extras, which have no numbers of their own: by name,
    /// after the specials that do. Adding a file can shift the others along,
    /// which is harmless: progress belongs to the file, not the number.
    private func numberExtras() {
        let specials = fetch(Episode.self).filter { $0.season == 0 && !$0.isMissing && $0.show != nil }
        for (_, ofShow) in Dictionary(grouping: specials, by: { $0.show?.persistentModelID }) {
            let extras = ofShow.filter(isUnnumberedExtra)
            guard !extras.isEmpty else { continue }
            let taken = ofShow.filter { !isUnnumberedExtra($0) }.compactMap { $0.lastNumber ?? $0.number }
            var next = (taken.max() ?? 0) + 1
            for extra in extras.sorted(by: { $0.path.localizedStandardCompare($1.path) == .orderedAscending }) {
                if extra.number != next { extra.number = next }
                next += 1
            }
        }
    }

    /// Whether an episode got its place from being in an extras folder (or in
    /// a movie's "extras"), not by hand or from a binge.json's number for it.
    private func isUnnumberedExtra(_ episode: Episode) -> Bool {
        guard !episode.isManual else { return false }
        let details = seriesFiles.details(for: episode.path, libraryFolder: episode.folderPath)
        if details.isBroken && episode.number != nil { return false }   // left as it was
        if details.lists(episode.path) { return false }
        if details.movie != nil { return true }
        return LibraryNames.parse(LibraryPath.relative(episode.path, to: episode.folderPath),
                                  libraryFolderName: (episode.folderPath as NSString).lastPathComponent)?.isExtra == true
    }

    /// Puts what a binge.json says about the series on its show.
    private func apply(_ series: SeriesFile, to show: Show) {
        set(show, \.seriesFilePath, series.path)
        set(show, \.title, series.title)
        set(show, \.overview, series.overview)
        set(show, \.genres, joined(series.genres))
        set(show, \.network, series.network)
        set(show, \.cast, joined(series.cast))
        set(show, \.posterPath, series.posterPath)
    }

    private func apply(_ movie: MediaCatalog.Movie, from path: String, to show: Show) {
        set(show, \.seriesFilePath, path)
        set(show, \.title, movie.title)
        set(show, \.overview, movie.overview)
        set(show, \.genres, joined(movie.genres))
        set(show, \.director, movie.director)
        set(show, \.cast, joined(movie.cast))
        set(show, \.posterPath, movie.posterPath)
    }

    private func set<T: Equatable>(_ show: Show, _ path: ReferenceWritableKeyPath<Show, T>, _ value: T) {
        if show[keyPath: path] != value { show[keyPath: path] = value }
    }

    private func joined(_ list: [String]) -> String? { list.isEmpty ? nil : list.joined(separator: ", ") }

    /// Forgets the details of shows whose binge.json has been deleted, or
    /// doesn't cover them any more. One in a folder that wasn't scanned (the
    /// NAS is off), or that has mistakes for now, keeps its details.
    private func clearOldSeriesDetails(inFolders folders: [String], described: Set<ObjectIdentifier>) {
        let withMistakes = Set(seriesFileProblems.map(\.path))
        for show in fetch(Show.self) {
            guard let path = show.seriesFilePath, !withMistakes.contains(path),
                  !described.contains(ObjectIdentifier(show)),
                  folders.contains(where: { LibraryPath.isInside(path, $0) }) else { continue }
            show.seriesFilePath = nil
            show.overview = nil
            show.genres = nil
            show.network = nil
            show.director = nil
            show.cast = nil
            show.posterPath = nil
        }
    }

    // MARK: - Fixing episodes by hand

    /// Sets an episode's show, season and number by hand (from Unsorted's
    /// "Fix…" or Edit Episode Info). Later scans leave them alone.
    func setManualInfo(for episode: Episode, showName: String, season: Int, number: Int, title: String?,
                       isMovie: Bool = false) {
        let cleaned = ShowName.clean(showName)
        let showTitle = cleaned.title.isEmpty ? showName.trimmingCharacters(in: .whitespaces) : cleaned.title
        var shows = ShowIndex(fetch(Show.self), context: context)
        let show = shows.show(title: showTitle, year: cleaned.year, isMovie: isMovie)
        episode.show = show
        if show.category == nil {
            show.category = MediaCategory.fromFolders(LibraryPath.relative(episode.path, to: episode.folderPath),
                                                      libraryFolderName: (episode.folderPath as NSString).lastPathComponent)
        }
        episode.season = season
        episode.number = number
        episode.lastNumber = nil
        let trimmedTitle = title?.trimmingCharacters(in: .whitespaces)
        episode.title = (trimmedTitle?.isEmpty ?? true) ? nil : trimmedTitle
        episode.isManual = true
        numberExtras()
        deleteEmptyShows()
        save()
    }

    /// Forgets hand-set info and goes back to what the file name says.
    func clearManualInfo(for episode: Episode) {
        episode.isManual = false
        var shows = ShowIndex(fetch(Show.self), context: context)
        applyParse(to: episode, relativePath: LibraryPath.relative(episode.path, to: episode.folderPath),
                   folderPath: episode.folderPath, shows: &shows)
        shows.setCategories()
        numberExtras()
        deleteEmptyShows()
        save()
    }

    // MARK: - Playing

    /// Plays an episode from `startAtMs`, or explains why it can't (BG-201/202)
    /// when its folder is offline. Views go through WatchProgress.play, which
    /// works out where to resume.
    func play(_ episode: Episode, with player: PlayerController, startAtMs: Int = 0,
              tracks: TrackPreference? = nil) {
        let status = status(of: episode.folderPath)
        guard status.isReachable else {
            errors.report(status.errorCode ?? .folderOffline,
                          detail: "\(episode.path)\nLibrary folder: \(episode.folderPath)")
            return
        }
        player.open(episode.url, title: episode.playerTitle, startAtMs: startAtMs, tracks: tracks)
    }

    // MARK: - Helpers

    /// Shows no episode points to (not even a missing one) have nothing left
    /// to keep. Worked out from the episodes' side, so a show is never deleted
    /// while an episode still belongs to it.
    private func deleteEmptyShows() {
        let inUse = Set(fetch(Episode.self).compactMap { $0.show?.persistentModelID })
        for show in fetch(Show.self) where !inUse.contains(show.persistentModelID) {
            context.delete(show)
        }
    }

    func fetch<T: PersistentModel>(_ type: T.Type) -> [T] {
        do {
            return try context.fetch(FetchDescriptor<T>())
        } catch {
            errors.report(.unexpected, detail: "Reading \(T.self) records failed: \(error)")
            return []
        }
    }

    private func save() {
        guard context.hasChanges else { return }
        defer { cardsChanged() }
        do {
            try context.save()
        } catch {
            errors.report(.databaseSaveFailed, detail: "\(error)")
        }
    }

    /// Mac: rescans when a volume holding a library folder mounts (the NAS
    /// comes back) or unmounts (so its shows show as offline straight away).
    /// The iPad app rescans whenever it comes back to the front instead.
    private func watchVolumes() {
        #if os(macOS)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let volume = (note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL).map(LibraryPath.normalized)
                MainActor.assumeIsolated {
                    guard let self, let volume else { return }
                    let affected = self.fetch(LibraryFolder.self).contains {
                        $0.path == volume || LibraryPath.isInside($0.path, volume)
                    }
                    if affected { Task { await self.rescan() } }
                }
            }
            volumeObservers.append(observer)
        }
        #endif
    }
}

/// A binge.json with mistakes in it.
struct SeriesFileProblem: Identifiable, Equatable {
    let path: String
    let message: String
    /// A catalog whose other titles are in use.
    let isPartial: Bool
    var id: String { path }
}

/// Finds or creates the Show for a title during one scan, so the same show
/// isn't created twice, and collects what the scan said about each.
@MainActor
struct ShowIndex {
    private var byKey: [String: Show]
    /// Every show with a name, whatever its year, by its key without one.
    private var byName: [String: [Show]]
    private let context: ModelContext

    private struct Category {
        let show: Show
        let name: String?
        /// From a binge.json, rather than from a folder's name.
        let isStated: Bool
        let path: String
    }
    private var categories: [ObjectIdentifier: Category] = [:]
    /// Shows a binge.json described in this scan.
    private(set) var described: Set<ObjectIdentifier> = []

    init(_ shows: [Show], context: ModelContext) {
        byKey = Dictionary(shows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        byName = Dictionary(grouping: shows) { ShowName.key(title: $0.title, year: nil, isMovie: $0.isMovie) }
        self.context = context
    }

    mutating func show(title: String, year: Int?, isMovie: Bool = false) -> Show {
        let key = ShowName.key(title: title, year: year, isMovie: isMovie)
        if let show = byKey[key] { return show }

        let plainKey = ShowName.key(title: title, year: nil, isMovie: isMovie)
        if year == nil {
            // "Doctor Who" with no year joins "Doctor Who (2005)" if that's the only Doctor Who.
            if let sameName = byName[plainKey], sameName.count == 1 { return sameName[0] }
        } else if let yearless = byKey[plainKey] {
            // A show first seen without a year gets this one.
            byKey[plainKey] = nil
            yearless.year = year
            yearless.key = key
            byKey[key] = yearless
            return yearless
        }

        let show = Show(key: key, title: title, year: year)
        show.isMovie = isMovie
        context.insert(show)
        byKey[key] = show
        byName[plainKey, default: []].append(show)
        return show
    }

    /// Remembers the category one of a show's files gives it. A show in two
    /// places goes by a binge.json's word, then by the first path A–Z, so it
    /// doesn't switch from scan to scan.
    mutating func note(_ show: Show, category: String?, folderCategory: String?, path: String, isDescribed: Bool) {
        let id = ObjectIdentifier(show)
        if isDescribed { described.insert(id) }
        let new = Category(show: show, name: category ?? folderCategory, isStated: category != nil, path: path)
        if let old = categories[id] {
            let isBetter = new.isStated != old.isStated ? new.isStated
                : (new.name != nil) != (old.name != nil) ? new.name != nil : new.path < old.path
            guard isBetter else { return }
        }
        categories[id] = new
    }

    func setCategories() {
        for category in categories.values where category.show.category != category.name {
            category.show.category = category.name
        }
    }
}

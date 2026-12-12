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

    /// Binge.json files that can't be used, and why (BG-207).
    var seriesFileProblems: [(path: String, message: String)] {
        seriesFiles.all.compactMap { file in
            if case .failure(let problem) = file.result { (file.path, problem.message) } else { nil }
        }
    }

    // MARK: - Library folders

    /// Adds a folder and scans it. Reports BG-203 if it overlaps one already added.
    @discardableResult
    func addFolder(_ url: URL) async -> Bool {
        let path = LibraryPath.normalized(url)
        if lostAccess.contains(path) {
            // Picked again after its permission was lost: it's back.
            lostAccess.remove(path)
            await rescan()
            return true
        }
        if let clash = fetch(LibraryFolder.self).first(where: { LibraryPath.overlaps($0.path, path) }) {
            errors.report(.folderOverlaps, detail: "You picked: \(path)\nAlready in the library: \(clash.path)")
            #if os(iOS)
            if clash.path != path { FolderAccess.forget(path) }
            #endif
            return false
        }
        context.insert(LibraryFolder(path: path))
        save()
        await rescan()
        return true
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
        clearOldSeriesDetails(inFolders: scannedFolders)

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
        var parsed = EpisodeParser.parse(relativePath, libraryFolderName: folderName)
        var series: SeriesFile?
        switch seriesFiles.covering(episode.path, libraryFolder: folderPath)?.result {
        case .success(let file):
            series = file
        case .failure where episode.show != nil:
            // The binge.json is broken, perhaps half-written. Keep what we
            // had rather than flip to the file names and back.
            return
        case .failure, nil:
            break
        }

        let entry = series.flatMap { file in
            file.entry(forFile: episode.path)
                ?? parsed.flatMap { $0.isExtra ? nil : file.entry(season: $0.season, episode: $0.episode) }
        }
        if episode.overview != entry?.overview { episode.overview = entry?.overview }
        if episode.airDate != entry?.airDate { episode.airDate = entry?.airDate }
        guard !episode.isManual else { return }

        if let series {
            if let entry {
                parsed = ParsedEpisode(showTitle: series.title, showYear: series.year, season: entry.season,
                                       episode: entry.episode, lastEpisode: entry.lastEpisode,
                                       episodeTitle: entry.title ?? parsed?.episodeTitle)
            } else {
                parsed?.showTitle = series.title
                parsed?.showYear = series.year
            }
        }
        let show = parsed.map { shows.show(title: $0.showTitle, year: $0.showYear) }
        if let show, let series { apply(series, to: show) }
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

    /// Whether an episode got its place from being in an extras folder, not
    /// by hand or from a binge.json.
    private func isUnnumberedExtra(_ episode: Episode) -> Bool {
        guard !episode.isManual else { return false }
        switch seriesFiles.covering(episode.path, libraryFolder: episode.folderPath)?.result {
        case .success(let file) where file.entry(forFile: episode.path) != nil: return false
        case .failure where episode.number != nil: return false   // left as it was
        default: break
        }
        return EpisodeParser.parse(LibraryPath.relative(episode.path, to: episode.folderPath),
                                   libraryFolderName: (episode.folderPath as NSString).lastPathComponent)?.isExtra == true
    }

    /// Puts what a binge.json says about the series on its show.
    private func apply(_ series: SeriesFile, to show: Show) {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Show, T>, _ value: T) {
            if show[keyPath: path] != value { show[keyPath: path] = value }
        }
        func joined(_ list: [String]) -> String? { list.isEmpty ? nil : list.joined(separator: ", ") }
        set(\.seriesFilePath, series.path)
        set(\.title, series.title)
        set(\.overview, series.overview)
        set(\.genres, joined(series.genres))
        set(\.network, series.network)
        set(\.cast, joined(series.cast))
        set(\.posterPath, series.posterPath)
    }

    /// Forgets the details of shows whose binge.json has been deleted. One in
    /// a folder that wasn't scanned (the NAS is off), or that's broken for
    /// now, keeps its details.
    private func clearOldSeriesDetails(inFolders folders: [String]) {
        let found = Set(seriesFiles.all.map(\.path))
        for show in fetch(Show.self) {
            guard let path = show.seriesFilePath, !found.contains(path),
                  folders.contains(where: { LibraryPath.isInside(path, $0) }) else { continue }
            show.seriesFilePath = nil
            show.overview = nil
            show.genres = nil
            show.network = nil
            show.cast = nil
            show.posterPath = nil
        }
    }

    // MARK: - Fixing episodes by hand

    /// Sets an episode's show, season and number by hand (from Unsorted's
    /// "Fix…" or Edit Episode Info). Later scans leave them alone.
    func setManualInfo(for episode: Episode, showName: String, season: Int, number: Int, title: String?) {
        let cleaned = ShowName.clean(showName)
        let showTitle = cleaned.title.isEmpty ? showName.trimmingCharacters(in: .whitespaces) : cleaned.title
        var shows = ShowIndex(fetch(Show.self), context: context)
        episode.show = shows.show(title: showTitle, year: cleaned.year)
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

/// Finds or creates the Show for a title during one scan, so the same show
/// isn't created twice.
@MainActor
struct ShowIndex {
    private var byKey: [String: Show]
    private let context: ModelContext

    init(_ shows: [Show], context: ModelContext) {
        byKey = Dictionary(shows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        self.context = context
    }

    mutating func show(title: String, year: Int?) -> Show {
        let key = ShowName.key(title: title, year: year)
        if let show = byKey[key] { return show }

        let plainKey = ShowName.key(title: title, year: nil)
        if year == nil {
            // "Doctor Who" with no year joins "Doctor Who (2005)" if that's the only Doctor Who.
            let sameName = byKey.values.filter { ShowName.key(title: $0.title, year: nil) == plainKey }
            if sameName.count == 1 { return sameName[0] }
        } else if let yearless = byKey[plainKey] {
            // A show first seen without a year gets this one.
            byKey[plainKey] = nil
            yearless.year = year
            yearless.key = key
            byKey[key] = yearless
            return yearless
        }

        let show = Show(key: key, title: title, year: year)
        context.insert(show)
        byKey[key] = show
        return show
    }
}

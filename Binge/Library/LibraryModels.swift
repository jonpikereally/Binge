//
//  LibraryModels.swift
//  Binge
//
//  What Binge stores about your library (SwiftData). Three kinds of record
//  (the people who watch are in Profiles/ProfileModels.swift):
//
//    LibraryFolder  a folder you added, on the Mac or a NAS share
//    Show           one TV show or movie, found from folder and file names
//    Episode        one video file. Files Binge couldn't place (no season or
//                   episode number) are Episodes with no show: the Unsorted bucket.
//
//  An Episode is never deleted when its file disappears. It's marked missing
//  and hidden, so watch progress (milestone 3) survives a NAS being off, a
//  folder being removed and re-added, or a file being renamed or moved: the
//  scan recognises the file again by its fingerprint (see FileFingerprint).
//
//  Adding a property with a default value later is fine: SwiftData migrates
//  the store automatically.
//

import Foundation
import SwiftData

@Model
final class LibraryFolder {
    /// Absolute path without a trailing slash, e.g. /Volumes/TV.
    @Attribute(.unique) var path: String
    var addedAt: Date
    /// The smb:// address of the NAS share holding the folder, remembered
    /// while it's mounted so Binge can offer to reconnect it later.
    var remountURL: String?
    /// When the folder was last scanned successfully.
    var lastScanAt: Date?

    init(path: String, addedAt: Date = .now) {
        self.path = path
        self.addedAt = addedAt
    }

    /// The folder's own name, e.g. "TV".
    var name: String { (path as NSString).lastPathComponent }
}

@Model
final class Show {
    /// How shows are matched up: the title in lower case without punctuation,
    /// plus the year when there is one ("doctor who|2005"). See ShowName.key.
    @Attribute(.unique) var key: String
    var title: String
    var year: Int?
    var addedAt: Date

    /// Your last audio and subtitle track choice for this show, by track name
    /// (see MediaTracks.swift). Subtitles: "" means you turned them off.
    var preferredAudioTrack: String?
    var preferredSubtitleTrack: String?

    /// The show on TMDB (see Artwork), its poster's path there, and when
    /// Binge last searched. Searched with no match: tmdbID nil, date set.
    /// Settings → Artwork → Refresh All Artwork clears all three.
    var tmdbID: Int?
    var tmdbPosterPath: String?
    var tmdbSearchedAt: Date?

    /// True for a movie (or comedy special, concert…). Its Episodes are then its
    /// files: season 1 for the movie (2, 3… are further parts; two copies
    /// share a number) and season 0 for extras.
    var isMovie: Bool = false
    /// Where it's shown on the home screen (MediaCategory). Nil: the usual one.
    var category: String?
    var director: String?

    /// From the show's binge.json, if it has one (see SeriesFile): where that
    /// file is, and what it says. Genres and cast are joined with commas.
    var seriesFilePath: String?
    var overview: String?
    var genres: String?
    var network: String?
    var cast: String?
    /// The poster picture's full path.
    var posterPath: String?

    @Relationship(deleteRule: .nullify, inverse: \Episode.show)
    var episodes: [Episode] = []
    /// Other profiles' track choices for this show (the two above are the active one's).
    @Relationship(deleteRule: .cascade, inverse: \SavedTracks.show)
    var savedTracks: [SavedTracks] = []

    init(key: String, title: String, year: Int?, addedAt: Date = .now) {
        self.key = key
        self.title = title
        self.year = year
        self.addedAt = addedAt
    }

    /// "Doctor Who (2005)", or just the title when there's no year.
    var displayTitle: String {
        if let year { return "\(title) (\(year))" }
        return title
    }

    /// For sorting: ignores a leading "The", "A" or "An".
    var sortTitle: String {
        for article in ["The ", "A ", "An "] where title.hasPrefix(article) && title.count > article.count {
            return String(title.dropFirst(article.count))
        }
        return title
    }

    /// Episodes whose files were there at the last scan, in season and episode order.
    var presentEpisodes: [Episode] {
        episodes.filter { !$0.isMissing && $0.season != nil }.sorted(by: Episode.airOrder)
    }

    var categoryName: String { category ?? (isMovie ? MediaCategory.movies : MediaCategory.tv) }

    var isPresent: Bool { episodes.contains { !$0.isMissing && $0.season != nil } }

    /// How many episodes are watched, of how many. For a movie: its parts,
    /// counting two copies of one as the same, and leaving out extras.
    var watchedCounts: (watched: Int, total: Int) {
        Self.watchedCounts(of: episodes.filter { !$0.isMissing && $0.season != nil }, isMovie: isMovie)
    }

    static func watchedCounts(of present: [Episode], isMovie: Bool) -> (watched: Int, total: Int) {
        guard isMovie else { return (present.filter(\.isWatched).count, present.count) }
        let parts = Dictionary(grouping: present.filter { $0.season != 0 }) { $0.number ?? 1 }
        return (parts.values.filter { $0.contains(where: \.isWatched) }.count, parts.count)
    }

    /// "2 seasons · 22 episodes" for the present episodes (specials aren't a season).
    /// A movie's year and genres instead: "1999 · Comedy".
    var countsText: String { countsText(present: presentEpisodes) }

    func countsText(present: [Episode]) -> String {
        if isMovie { return [year.map(String.init), genres].compactMap { $0 }.joined(separator: " · ") }
        let seasons = Set(present.compactMap(\.season).filter { $0 > 0 }).count
        return "\(seasons) \(seasons == 1 ? "season" : "seasons") · \(present.count) \(present.count == 1 ? "episode" : "episodes")"
    }
}

@Model
final class Episode {
    /// Where the file is now. Changes when the file is renamed or moved.
    @Attribute(.unique) var path: String
    /// The library folder it was found in (that folder's path).
    var folderPath: String
    var fileSize: Int64
    var modifiedAt: Date
    /// Identifies the file's contents so a renamed or moved file is
    /// recognised. Nil if the file couldn't be read. See FileFingerprint.
    var fingerprint: String?
    /// True when the last scan of its folder didn't find the file, or its
    /// folder was removed from the library. Missing episodes are hidden.
    var isMissing: Bool = false
    var addedAt: Date

    /// Nil for Unsorted files.
    var show: Show?
    /// Nil for Unsorted files. 0 is Specials.
    var season: Int?
    var number: Int?
    /// The last episode of a double episode (S01E01E02 → 2), otherwise nil.
    var lastNumber: Int?
    /// Episode title from the file name, e.g. "Diversity Day", if it had one.
    var title: String?

    /// From the show's binge.json: what it's about, and "2009-09-17".
    var overview: String?
    var airDate: String?

    /// True once you've set the show, season and episode by hand
    /// ("Fix…" in Unsorted, or Edit Episode Info). Scans then leave them alone.
    var isManual: Bool = false

    // MARK: Watch progress (see ProgressRules and WatchProgress)
    // This is the active profile's. Everyone else's is in savedProgress.

    /// Where to carry on from, in milliseconds. 0 means from the start: never
    /// played, stopped in the first few seconds, or finished.
    var positionMs: Int = 0
    /// The file's length as the player last reported it. 0 until it's played.
    var durationMs: Int = 0
    /// Played past the watched threshold, or marked watched by hand. Stays
    /// set when you rewatch part of it, until you mark it unwatched.
    var isWatched: Bool = false
    /// When it first counted as watched.
    var watchedAt: Date?
    /// When it was last played, for "Continue Watching" (milestone 4).
    var lastPlayedAt: Date?

    /// Other profiles' progress in this episode.
    @Relationship(deleteRule: .cascade, inverse: \SavedProgress.episode)
    var savedProgress: [SavedProgress] = []

    init(path: String, folderPath: String, fileSize: Int64, modifiedAt: Date,
         fingerprint: String?, addedAt: Date = .now) {
        self.path = path
        self.folderPath = folderPath
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.fingerprint = fingerprint
        self.addedAt = addedAt
    }

    var url: URL { URL(fileURLWithPath: path) }
    var fileName: String { (path as NSString).lastPathComponent }

    /// "E3", or "E1–2" for a double episode.
    var numberLabel: String {
        guard let number else { return "" }
        if let lastNumber { return "E\(number)–\(lastNumber)" }
        return "E\(number)"
    }

    /// "S2E3", or "Special 4" for season 0.
    var seasonEpisodeLabel: String {
        guard let season else { return "" }
        if show?.isMovie == true {
            if season == 0 { return "Extra" }
            let hasParts = show?.episodes.contains { !$0.isMissing && $0.season == 1 && ($0.number ?? 1) > 1 } == true
            return hasParts ? "Part \(number ?? 1)" : ""
        }
        if season == 0 { return "Special \(number.map(String.init) ?? "")" }
        return "S\(season)\(numberLabel)"
    }

    /// What the player shows: "The Office · S2E3 · Diversity Day".
    var playerTitle: String {
        guard let show else { return (fileName as NSString).deletingPathExtension }
        return [show.title, seasonEpisodeLabel, title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Partway through: there's a saved position to resume from. (The length
    /// can be unknown if VLC never worked it out.)
    var isInProgress: Bool { positionMs > 0 && (durationMs == 0 || positionMs < durationMs) }

    /// Whether the active profile has done anything with it.
    var hasWatchHistory: Bool { positionMs > 0 || isWatched || watchedAt != nil || lastPlayedAt != nil }

    /// How far through the saved position is, 0…1 (0 when the length is unknown).
    var progressFraction: Double {
        durationMs > 0 ? min(1, Double(positionMs) / Double(durationMs)) : 0
    }

    /// "12 min left", "Under a minute left", or "Partway through" when the length is unknown.
    var timeLeftText: String {
        guard durationMs > 0 else { return "Partway through" }
        let minutesLeft = (durationMs - positionMs) / 60_000
        return minutesLeft < 1 ? "Under a minute left" : "\(minutesLeft) min left"
    }

    /// When you last did anything with it: played it or marked it watched.
    var lastActivity: Date? {
        switch (lastPlayedAt, watchedAt) {
        case let (played?, watched?): max(played, watched)
        case let (played?, nil): played
        case let (nil, watched?): watched
        case (nil, nil): nil
        }
    }

    /// Sort order within a show: by season, then episode, then file name.
    static func airOrder(_ a: Episode, _ b: Episode) -> Bool {
        if a.season != b.season { return (a.season ?? .max) < (b.season ?? .max) }
        if a.number != b.number { return (a.number ?? .max) < (b.number ?? .max) }
        return a.fileName.localizedStandardCompare(b.fileName) == .orderedAscending
    }
}

/// Opens the store that holds the library.
@MainActor
enum LibraryDatabase {
    static let schema = Schema([LibraryFolder.self, Show.self, Episode.self,
                                Profile.self, SavedProgress.self, SavedTracks.self])

    /// ~/Library/Application Support/Binge/Library.store, unless Binge was
    /// started with `--args -LibraryStorePath /some/file.store` to try things
    /// out on a separate library without touching the real one.
    /// True when Binge was started with `-LibraryStorePath`: a test library.
    nonisolated static var usesCustomStore: Bool {
        !(UserDefaults.standard.string(forKey: "LibraryStorePath") ?? "").isEmpty
    }

    static var storeURL: URL {
        if let override = UserDefaults.standard.string(forKey: "LibraryStorePath"), !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return URL.applicationSupportDirectory.appending(path: "Binge/Library.store")
    }

    /// The app's store. While unit tests run, a throwaway in-memory one, so
    /// tests never touch (or scan) your real library. If the real store won't
    /// open, reports BG-901 and carries on with an in-memory one.
    static func makeContainer(errors: ErrorCenter) -> ModelContainer {
        if AppInfo.isRunningTests { return inMemory() }
        do {
            try FileManager.default.createDirectory(
                at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let config = ModelConfiguration(schema: schema, url: storeURL)
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            errors.report(.databaseOpenFailed, detail: "\(storeURL.path): \(error)")
            return inMemory()
        }
    }

    static func inMemory() -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        // An in-memory store can't fail to open short of a broken schema, which
        // the unit tests would catch first.
        return try! ModelContainer(for: schema, configurations: config)
    }
}

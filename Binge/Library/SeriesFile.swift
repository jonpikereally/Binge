//
//  SeriesFile.swift
//  Binge
//
//  binge.json: an optional file in a series' folder that says what the series
//  and its episodes are, usually written by an AI assistant that was pointed
//  at the folder. The format, and the instructions to give the assistant, are
//  in SeriesFileGuide.md (which the app bundles and copies for you).
//
//  It covers every video in its folder and the folders below it; the nearest
//  binge.json above a video wins. What it says beats what the file names say,
//  but not what you set by hand with Edit Episode Info.
//
//  A binge.json can also describe a whole media folder: see MediaCatalog.
//
//  Reading is forgiving about things that don't matter (unknown keys, a
//  number in quotes) and strict about things that do, with a message for each
//  problem that says where it is, so it can be pasted back to the assistant.
//

import Foundation

/// What one binge.json says.
struct SeriesFile: Sendable, Equatable {
    static let fileName = "binge.json"
    /// The newest format this version of Binge reads (the file's "binge" number).
    /// 1 is one series; 2 is a whole media folder (MediaCatalog).
    static let version = 2
    /// A bigger file than this isn't a series file.
    static let maxBytes = 5_000_000

    struct Entry: Sendable, Equatable {
        /// The video's path relative to the binge.json, if given.
        var file: String?
        var season: Int
        var episode: Int
        var lastEpisode: Int?
        var title: String?
        var overview: String?
        /// "2009-09-17".
        var airDate: String?
    }

    /// Where the binge.json is.
    let path: String
    var title: String
    var year: Int?
    /// "Documentaries", say. Nil: TV Shows, unless its folder says otherwise.
    var category: String?
    var overview: String?
    var genres: [String] = []
    var network: String?
    var cast: [String] = []
    /// The poster picture's path relative to the binge.json.
    var poster: String?

    private var byFile: [String: Entry] = [:]
    private var byNumber: [[Int]: Entry] = [:]

    /// The videos it lists, as `fileKey`s.
    var fileKeys: [String] { Array(byFile.keys) }

    /// The folder the binge.json is in.
    var folder: String { (path as NSString).deletingLastPathComponent }

    var posterPath: String? { poster.map { folder + "/" + $0 } }

    /// The entry that names this video.
    func entry(forFile filePath: String) -> Entry? {
        byFile[Self.fileKey(LibraryPath.relative(filePath, to: folder))]
    }

    /// The entry for a season and episode, for a video the file doesn't name
    /// (it was renamed since, say).
    func entry(season: Int, episode: Int) -> Entry? {
        byNumber[[season, episode]]
    }

    /// Paths match however accents are stored and whatever the capitals,
    /// because macOS, NAS shares and assistants all differ.
    static func fileKey(_ relativePath: String) -> String {
        var path = relativePath
        if path.hasPrefix("./") { path.removeFirst(2) }
        while path.hasSuffix("/") { path.removeLast() }
        return path.precomposedStringWithCanonicalMapping.lowercased()
    }

    // MARK: - Reading

    /// Why a binge.json can't be used: every problem found, one per line.
    struct Problem: Error, Equatable {
        let message: String
    }

    /// What a binge.json can describe.
    enum Contents: Sendable, Equatable {
        case series(SeriesFile)
        case catalog(MediaCatalog)
    }

    static func read(_ data: Data, path: String) throws -> Contents {
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            let reason = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw Problem(message: "It isn't valid JSON. \(reason ?? error.localizedDescription)")
        }
        guard let top = json as? [String: Any] else {
            throw Problem(message: "The file must be one JSON object: { … }.")
        }

        var reader = FieldReader()
        if let version = reader.int(top, "binge", in: ""), version > Self.version {
            throw Problem(message: "It's format \(version), but this Binge only reads up to format \(Self.version). Update Binge, or set \"binge\" to \(Self.version).")
        }
        if top["titles"] != nil { return .catalog(try MediaCatalog.read(top, path: path)) }

        let file = make(top, path: path, place: "", reader: &reader)
        guard reader.problems.isEmpty else {
            let shown = reader.problems.prefix(12)
            let more = reader.problems.count - shown.count
            throw Problem(message: (shown + (more > 0 ? ["…and \(more) more."] : [])).joined(separator: "\n"))
        }
        return .series(file)
    }

    /// One series, from its own binge.json or from a catalog's list (`place`
    /// says where). Anything wrong goes in `reader.problems`.
    static func make(_ top: [String: Any], path: String, place outer: String, reader: inout FieldReader) -> SeriesFile {
        let title = reader.text(top, "title", in: outer)
        if title == nil {
            reader.problems.append("\(outer.isEmpty ? "" : "\(outer): ")\"title\" is missing: it must be the series' name.")
        }

        var file = SeriesFile(path: path, title: title ?? "")
        file.year = reader.int(top, "year", in: outer, range: 1900...2200)
        file.category = reader.text(top, "category", in: outer).map(MediaCategory.canonical)
        file.overview = reader.text(top, "overview", in: outer)
        file.genres = reader.list(top, "genres", in: outer)
        file.network = reader.text(top, "network", in: outer)
        file.cast = reader.list(top, "cast", in: outer)
        file.poster = reader.relativePath(top, "poster", in: outer)

        let episodes = top["episodes"]
        if let episodes, !(episodes is NSNull), !(episodes is [Any]) {
            reader.problems.append("\(outer.isEmpty ? "" : "\(outer): ")\"episodes\" must be a list: [ … ].")
        }
        for (index, item) in ((episodes as? [Any]) ?? []).enumerated() {
            let place = "\(outer.isEmpty ? "" : "\(outer).")episodes[\(index)]"
            guard let item = item as? [String: Any] else {
                reader.problems.append("\(place) must be an object: { … }.")
                continue
            }
            let before = reader.problems.count
            let name = reader.relativePath(item, "file", in: place)
            let season = reader.int(item, "season", in: place, range: 0...9999)
            let number = reader.int(item, "episode", in: place, range: 0...9999)
            let last = reader.int(item, "lastEpisode", in: place, range: 0...9999)
            let airDate = reader.date(item, "airDate", in: place)
            guard reader.problems.count == before else { continue }
            guard let season, let number else {
                reader.problems.append("\(place) needs both \"season\" and \"episode\" numbers.")
                continue
            }
            if let last, last < number {
                reader.problems.append("\(place): \"lastEpisode\" (\(last)) is before \"episode\" (\(number)).")
                continue
            }
            let entry = Entry(file: name, season: season, episode: number, lastEpisode: last == number ? nil : last,
                              title: reader.text(item, "title", in: place),
                              overview: reader.text(item, "overview", in: place), airDate: airDate)
            if let name, file.byFile.updateValue(entry, forKey: fileKey(name)) != nil {
                reader.problems.append("\(place): \"\(name)\" is listed more than once.")
            }
            if file.byNumber[[season, number]] == nil { file.byNumber[[season, number]] = entry }
        }

        return file
    }

    private init(path: String, title: String) {
        self.path = path
        self.title = title
    }
}

/// Reads fields out of a JSON object, collecting what's wrong. A missing or
/// null field is never a problem here.
struct FieldReader {
    var problems: [String] = []

    private func name(_ key: String, _ place: String) -> String {
        place.isEmpty ? "\"\(key)\"" : "\(place): \"\(key)\""
    }

    private func value(_ object: [String: Any], _ key: String) -> Any? {
        let value = object[key]
        return value is NSNull ? nil : value
    }

    mutating func text(_ object: [String: Any], _ key: String, in place: String) -> String? {
        guard let value = value(object, key) else { return nil }
        guard let text = value as? String else {
            problems.append("\(name(key, place)) must be text in quotes.")
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    mutating func int(_ object: [String: Any], _ key: String, in place: String,
                      range: ClosedRange<Int> = 0...1_000_000) -> Int? {
        guard let value = value(object, key) else { return nil }
        var number: Int?
        if let text = value as? String {
            number = Int(text.trimmingCharacters(in: .whitespaces))
        } else if let boxed = value as? NSNumber, CFGetTypeID(boxed) != CFBooleanGetTypeID() {
            number = Int(exactly: boxed.doubleValue)
        }
        guard let number, range.contains(number) else {
            problems.append("\(name(key, place)) must be a whole number from \(range.lowerBound) to \(range.upperBound).")
            return nil
        }
        return number
    }

    /// A list of words, or one piece of text. Objects with a "name" (and
    /// perhaps a "role" or "character") become "Name as Role".
    mutating func list(_ object: [String: Any], _ key: String, in place: String) -> [String] {
        guard let value = value(object, key) else { return [] }
        let items = value as? [Any] ?? [value]
        var result: [String] = []
        for item in items {
            if let text = item as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { result.append(trimmed) }
            } else if let person = item as? [String: Any], let name = person["name"] as? String {
                let role = (person["role"] ?? person["character"]) as? String
                result.append(role.map { $0.isEmpty ? name : "\(name) as \($0)" } ?? name)
            } else {
                problems.append("\(name(key, place)) must be a list of text.")
                return []
            }
        }
        return result
    }

    /// One path, or a list of them.
    mutating func relativePaths(_ object: [String: Any], _ key: String, in place: String) -> [String] {
        guard let items = value(object, key) as? [Any] else {
            return relativePath(object, key, in: place).map { [$0] } ?? []
        }
        return items.compactMap { relativePath([key: $0], key, in: place) }
    }

    /// A path that stays inside the binge.json's folder.
    mutating func relativePath(_ object: [String: Any], _ key: String, in place: String) -> String? {
        guard let path = text(object, key, in: place) else { return nil }
        guard !path.hasPrefix("/"), !path.hasPrefix("~"), !path.contains("://"),
              !path.split(separator: "/").contains("..") else {
            problems.append("\(name(key, place)) must be a path relative to the folder binge.json is in, not \"\(path)\".")
            return nil
        }
        return path
    }

    mutating func date(_ object: [String: Any], _ key: String, in place: String) -> String? {
        guard let text = text(object, key, in: place) else { return nil }
        guard SeriesDate.parse(text) != nil else {
            problems.append("\(name(key, place)) must be a date like \"2009-09-17\", not \"\(text)\".")
            return nil
        }
        return text
    }
}

/// Air dates: a day with no time or time zone.
enum SeriesDate {
    static func parse(_ text: String) -> Date? {
        guard text.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else { return nil }
        return try? Date(text, strategy: Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
    }

    /// "Sep 17, 2009", in your region's style.
    static func display(_ text: String) -> String? {
        guard let date = parse(text) else { return nil }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = .gmt
        return date.formatted(style)
    }
}

/// A binge.json a scan found: what it says, or what's wrong with it.
struct ScannedSeriesFile: Sendable {
    let path: String
    let result: Result<SeriesFile.Contents, SeriesFile.Problem>

    var folder: String { (path as NSString).deletingLastPathComponent }

    /// Reads one from disk. Blocking; call off the main thread.
    static func load(path: String, size: Int) -> ScannedSeriesFile {
        guard size <= SeriesFile.maxBytes else {
            return ScannedSeriesFile(path: path, result: .failure(.init(message: "It's far too big (\(size / 1_000_000) MB) to be a binge.json.")))
        }
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return ScannedSeriesFile(path: path, result: .success(try SeriesFile.read(data, path: path)))
        } catch let problem as SeriesFile.Problem {
            return ScannedSeriesFile(path: path, result: .failure(problem))
        } catch {
            return ScannedSeriesFile(path: path, result: .failure(.init(message: "It couldn't be read. \(error.localizedDescription)")))
        }
    }
}

/// Finds the binge.json that covers a video: the nearest one above it.
struct SeriesFileIndex {
    private var byFolder: [String: ScannedSeriesFile] = [:]

    init(_ files: [ScannedSeriesFile] = []) {
        for file in files { byFolder[file.folder] = file }
    }

    var all: [ScannedSeriesFile] { byFolder.values.sorted { $0.path < $1.path } }

    func covering(_ videoPath: String, libraryFolder: String) -> ScannedSeriesFile? {
        guard !byFolder.isEmpty else { return nil }
        var folder = (videoPath as NSString).deletingLastPathComponent
        while folder == libraryFolder || LibraryPath.isInside(folder, libraryFolder) {
            if let file = byFolder[folder] { return file }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// Everything the binge.json files above a video say about it. The nearest
    /// one that covers it wins; a catalog further up can still add a category.
    func details(for videoPath: String, libraryFolder: String) -> FileDetails {
        var details = FileDetails()
        guard !byFolder.isEmpty else { return details }
        var folder = (videoPath as NSString).deletingLastPathComponent
        while folder == libraryFolder || LibraryPath.isInside(folder, libraryFolder) {
            switch byFolder[folder]?.result {
            case .success(.series(let file)):
                if details.series == nil {
                    details.series = file
                    details.category = file.category
                    details.path = file.path
                }
            case .success(.catalog(let catalog)):
                if details.series == nil, let movie = catalog.movie(for: videoPath) {
                    details.movie = movie
                    details.category = movie.movie.category
                    details.path = catalog.path
                    return details
                }
                if let series = catalog.series(for: videoPath) {
                    details.category = series.category ?? details.category
                    if details.series == nil {
                        details.series = series
                        details.path = catalog.path
                    }
                    return details
                }
            case .failure:
                if details.series == nil { details.isBroken = true }
                return details
            case nil:
                break
            }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return details
    }

    /// Whether a catalog says to hide this video.
    func ignores(_ videoPath: String) -> Bool {
        byFolder.values.contains { file in
            if case .success(.catalog(let catalog)) = file.result, LibraryPath.isInside(videoPath, catalog.folder) {
                return catalog.ignores(videoPath)
            }
            return false
        }
    }

    /// Replaces what's known about some library folders with a new scan's finds.
    mutating func replace(inFolders folders: [String], with files: [ScannedSeriesFile]) {
        byFolder = byFolder.filter { entry in
            !folders.contains { entry.key == $0 || LibraryPath.isInside(entry.key, $0) }
        }
        for file in files { byFolder[file.folder] = file }
    }
}

/// The instructions to give an AI assistant.
enum SeriesFileGuide {
    /// SeriesFileGuide.md, as bundled with the app.
    static var text: String? {
        guard let url = Bundle.main.url(forResource: "SeriesFileGuide", withExtension: "md") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// What "Copy AI Instructions" puts on the clipboard.
    static func prompt(folder: String, guide: String) -> String {
        """
        Make a \(SeriesFile.fileName) for the TV series in this folder:

        \(folder)

        Follow these instructions exactly.

        \(guide)
        """
    }

    /// The folder a show's binge.json belongs in: the one holding all its
    /// files, above any season folders. Nil if that folder holds other shows
    /// too, because a binge.json there would claim them all.
    @MainActor
    static func folder(for show: Show, allEpisodes: [Episode]) -> String? {
        let episodes = show.presentEpisodes
        guard let first = episodes.first else { return nil }
        let root = first.folderPath
        var folder = (first.path as NSString).deletingLastPathComponent
        while folder != root, LibraryPath.isInside(folder, root) {
            let isPlain = EpisodeParser.classify(folder: (folder as NSString).lastPathComponent) == .plain
            if isPlain, episodes.allSatisfy({ LibraryPath.isInside($0.path, folder) }) { break }
            folder = (folder as NSString).deletingLastPathComponent
        }
        guard episodes.allSatisfy({ LibraryPath.isInside($0.path, folder) }) else { return nil }
        let sharesFolder = allEpisodes.contains {
            !$0.isMissing && $0.show != nil && $0.show !== show && LibraryPath.isInside($0.path, folder)
        }
        return sharesFolder ? nil : folder
    }
}

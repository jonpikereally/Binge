//
//  MediaCatalog.swift
//  Binge
//
//  A binge.json for a whole media folder: every movie and series in it, with
//  a category for each ("Movies", "Comedy Specials"…). It has a "titles" list,
//  where a series' own binge.json (SeriesFile.swift) has a "title". The format,
//  and the instructions for the AI assistant that writes it, are in
//  MediaCatalogGuide.md.
//
//  Movies are found by their file, series by their folder. A title with a
//  mistake is left out and reported; the rest are used. Videos no title
//  covers go by their names (LibraryNames).
//

import Foundation

struct MediaCatalog: Sendable, Equatable {

    struct Movie: Sendable, Equatable {
        var title: String
        var year: Int?
        var category: String
        var overview: String?
        var genres: [String] = []
        var director: String?
        var cast: [String] = []
        /// The poster picture's full path.
        var posterPath: String?
    }

    /// What a video is to its movie.
    enum Role: Sendable, Equatable {
        /// The movie, or part 2, 3… of one split over several files.
        case part(Int)
        case extra
    }

    /// Where the binge.json is.
    let path: String
    /// What's wrong with the titles that were left out.
    private(set) var problems: [String] = []
    private(set) var titleCount = 0

    private var movies: [Movie] = []
    private var series: [SeriesFile] = []
    /// By path relative to the binge.json (SeriesFile.fileKey).
    private var movieFiles: [String: (movie: Int, role: Role)] = [:]
    private var seriesFolders: [String: Int] = [:]
    private var seriesFiles: [String: Int] = [:]
    private var ignored: [String: Bool] = [:]

    static func == (a: MediaCatalog, b: MediaCatalog) -> Bool {
        a.path == b.path && a.movies == b.movies && a.series == b.series && a.problems == b.problems
    }

    var folder: String { (path as NSString).deletingLastPathComponent }

    var problemMessage: String? {
        guard !problems.isEmpty else { return nil }
        let shown = problems.prefix(12)
        let more = problems.count - shown.count
        return (shown + (more > 0 ? ["…and \(more) more."] : [])).joined(separator: "\n")
    }

    // MARK: - Looking up a video

    func movie(for videoPath: String) -> (movie: Movie, role: Role)? {
        guard let found = nearest(videoPath, in: movieFiles) else { return nil }
        return (movies[found.movie], found.role)
    }

    func series(for videoPath: String) -> SeriesFile? {
        (nearest(videoPath, in: seriesFiles) ?? nearest(videoPath, in: seriesFolders)).map { series[$0] }
    }

    func ignores(_ videoPath: String) -> Bool {
        nearest(videoPath, in: ignored) != nil
    }

    /// The value for the video itself, or for the nearest folder above it.
    private func nearest<T>(_ videoPath: String, in table: [String: T]) -> T? {
        guard !table.isEmpty else { return nil }
        var key = SeriesFile.fileKey(LibraryPath.relative(videoPath, to: folder))
        while !key.isEmpty {
            if let value = table[key] { return value }
            guard let slash = key.lastIndex(of: "/") else { return nil }
            key = String(key[..<slash])
        }
        return nil
    }

    // MARK: - Reading

    static func read(_ top: [String: Any], path: String) throws -> MediaCatalog {
        guard let titles = top["titles"] as? [Any] else {
            throw SeriesFile.Problem(message: "\"titles\" must be a list: [ … ].")
        }
        var catalog = MediaCatalog(path: path)
        var topReader = FieldReader()
        for name in topReader.relativePaths(top, "ignore", in: "") { catalog.ignored[SeriesFile.fileKey(name)] = true }
        catalog.problems = topReader.problems

        for (index, item) in titles.enumerated() {
            guard let item = item as? [String: Any] else {
                catalog.problems.append("titles[\(index)] must be an object: { … }.")
                continue
            }
            // Titles are easier to find by name than by counting 400 of them.
            let name = (item["title"] as? String).map { " (\($0))" } ?? ""
            let place = "titles[\(index)]\(name)"
            var reader = FieldReader()
            switch reader.text(item, "type", in: place)?.lowercased() {
            case "movie", "film": catalog.addMovie(item, place, &reader)
            case "series", "tv", "show", "tv show", "tv series": catalog.addSeries(item, place, &reader)
            default: reader.problems.append("\(place): \"type\" must be \"movie\" or \"series\".")
            }
            catalog.problems += reader.problems
        }
        return catalog
    }

    private init(path: String) { self.path = path }

    private mutating func addMovie(_ item: [String: Any], _ place: String, _ reader: inout FieldReader) {
        let title = reader.text(item, "title", in: place)
        if title == nil { reader.problems.append("\(place): \"title\" is missing.") }
        let files = reader.relativePaths(item, "file", in: place) + reader.relativePaths(item, "files", in: place)
        if files.isEmpty && reader.problems.isEmpty {
            reader.problems.append("\(place) needs a \"file\": the movie's video.")
        }
        let extras = reader.relativePaths(item, "extras", in: place)
        var movie = Movie(title: title ?? "", year: reader.int(item, "year", in: place, range: 1870...2200),
                          category: reader.text(item, "category", in: place).map(MediaCategory.canonical) ?? MediaCategory.movies)
        movie.overview = reader.text(item, "overview", in: place)
        movie.genres = reader.list(item, "genres", in: place)
        movie.director = reader.list(item, "director", in: place).joined(separator: ", ")
        if movie.director?.isEmpty == true { movie.director = nil }
        movie.cast = reader.list(item, "cast", in: place)
        movie.posterPath = reader.relativePath(item, "poster", in: place).map { folder + "/" + $0 }

        let roles = files.enumerated().map { ($1, Role.part($0 + 1)) } + extras.map { ($0, Role.extra) }
        for (name, _) in roles where movieFiles[SeriesFile.fileKey(name)] != nil {
            reader.problems.append("\(place): \"\(name)\" is listed more than once.")
        }
        guard reader.problems.isEmpty else { return }
        movies.append(movie)
        titleCount += 1
        for (name, role) in roles { movieFiles[SeriesFile.fileKey(name)] = (movies.count - 1, role) }
    }

    private mutating func addSeries(_ item: [String: Any], _ place: String, _ reader: inout FieldReader) {
        let folders = reader.relativePaths(item, "folder", in: place) + reader.relativePaths(item, "folders", in: place)
        let file = SeriesFile.make(item, path: path, place: place, reader: &reader)
        if folders.isEmpty && file.fileKeys.isEmpty && reader.problems.isEmpty {
            reader.problems.append("\(place) needs a \"folder\": the one its episodes are in.")
        }
        for name in folders where seriesFolders[SeriesFile.fileKey(name)] != nil {
            reader.problems.append("\(place): the folder \"\(name)\" is already another series'.")
        }
        guard reader.problems.isEmpty else { return }
        series.append(file)
        titleCount += 1
        for name in folders { seriesFolders[SeriesFile.fileKey(name)] = series.count - 1 }
        for key in file.fileKeys { seriesFiles[key] = series.count - 1 }
    }
}

/// What the binge.json files above a video say about it.
struct FileDetails {
    /// The nearest one can't be read, so keep what's known.
    var isBroken = false
    var series: SeriesFile?
    var movie: (movie: MediaCatalog.Movie, role: MediaCatalog.Role)?
    var category: String?
    /// The binge.json the series or movie came from.
    var path: String?

    /// Names this very video, so its name doesn't matter.
    func lists(_ videoPath: String) -> Bool {
        if case .part = movie?.role { return true }
        return series?.entry(forFile: videoPath) != nil
    }
}

/// The instructions for an AI assistant to describe a whole media folder.
enum MediaCatalogGuide {
    static var text: String? {
        guard let url = Bundle.main.url(forResource: "MediaCatalogGuide", withExtension: "md") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    static func prompt(folder: String, guide: String) -> String {
        """
        Make a \(SeriesFile.fileName) for everything in this media folder:

        \(folder)

        Follow these instructions exactly.

        \(guide)
        """
    }

    /// Puts the instructions for a library folder on the clipboard, or says why not (BG-208).
    @MainActor
    static func copy(folder: String, errors: ErrorCenter) -> Bool {
        guard let guide = text else {
            errors.report(.seriesGuideUnavailable, detail: "MediaCatalogGuide.md isn't in the app.")
            return false
        }
        Clipboard.copy(prompt(folder: folder, guide: guide))
        return true
    }
}

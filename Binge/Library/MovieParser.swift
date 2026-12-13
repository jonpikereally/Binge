//
//  MovieParser.swift
//  Binge
//
//  Movies, and the categories the library is browsed by.
//
//  Without a binge.json, the folder a video is in says what it is: "Movies",
//  "Documentaries" and "Comedy Specials" folders (and a few other names for
//  them) hold movies, one per file, unless a file or its folder has a season
//  in its name. Title and year come from the file name or its folder,
//  whichever has the year. Pure string work, like EpisodeParser, with
//  examples in MovieParserTests.
//

import Foundation

/// The groups on the home screen. A binge.json can name others.
enum MediaCategory {
    static let movies = "Movies"
    static let tv = "TV Shows"
    static let comedy = "Comedy Specials"
    static let documentaries = "Documentaries"

    /// The usual ones, in the order they're shown. Others come after, A–Z.
    static let standard = [movies, tv, comedy, documentaries]

    private static let names: [String: String] = [
        "movie": movies, "movies": movies, "film": movies, "films": movies,
        "feature films": movies, "my movies": movies,
        "tv": tv, "tv show": tv, "tv shows": tv, "tv series": tv, "television": tv,
        "shows": tv, "series": tv,
        "comedy special": comedy, "comedy specials": comedy, "stand up": comedy, "standup": comedy,
        "stand up comedy": comedy, "standup comedy": comedy, "stand up specials": comedy,
        "documentary": documentaries, "documentaries": documentaries, "docs": documentaries,
    ]

    /// "documentary" → "Documentaries"; anything unusual stays as it's written.
    static func canonical(_ text: String) -> String {
        names[ShowName.normalized(text)] ?? text
    }

    /// The category of the nearest folder named after one, if any.
    static func fromFolders(_ relativePath: String, libraryFolderName: String) -> String? {
        let folders = [libraryFolderName] + relativePath.split(separator: "/").dropLast().map(String.init)
        return folders.reversed().lazy.compactMap { names[ShowName.normalized($0)] }.first
    }

    static func inOrder(_ a: String, _ b: String) -> Bool {
        let first = standard.firstIndex(of: a) ?? .max
        let second = standard.firstIndex(of: b) ?? .max
        if first != second { return first < second }
        return a.localizedStandardCompare(b) == .orderedAscending
    }
}

/// What a file's name and folders say it is: a movie, or else an episode.
enum LibraryNames {
    static func parse(_ relativePath: String, libraryFolderName: String) -> ParsedEpisode? {
        MovieParser.parse(relativePath, libraryFolderName: libraryFolderName)
            ?? EpisodeParser.parse(relativePath, libraryFolderName: libraryFolderName)
    }
}

enum MovieParser {

    /// The movie a file is (or is an extra of), or nil if it isn't in a
    /// folder of movies or looks like an episode.
    static func parse(_ relativePath: String, libraryFolderName: String) -> ParsedEpisode? {
        guard let category = MediaCategory.fromFolders(relativePath, libraryFolderName: libraryFolderName),
              category != MediaCategory.tv else { return nil }
        var folders = relativePath.split(separator: "/").map(String.init)
        guard let fileName = folders.popLast() else { return nil }
        let base = (fileName as NSString).deletingPathExtension
        guard Marker.full(in: base) == nil else { return nil }

        // The folders between the file and the category's folder.
        var extrasFolder = false
        var movieFolder: String?
        for name in folders.reversed() {
            if MediaCategory.fromFolders(name + "/x", libraryFolderName: "") != nil { break }
            switch EpisodeParser.classify(folder: name) {
            case .season, .seasonPack, .release: return nil
            case .ignored:
                if movieFolder == nil, Pattern.extrasFolder.matches(name) { extrasFolder = true }
            case .plain:
                if movieFolder == nil { movieFolder = name }
            }
        }

        let fromFolder = movieFolder.map(clean)
        if extrasFolder, let movie = fromFolder, !movie.title.isEmpty {
            return ParsedEpisode(showTitle: movie.title, showYear: movie.year, season: 0, episode: 0,
                                 episodeTitle: EpisodeTitle.extra(base, showTitle: movie.title),
                                 isExtra: true, isMovie: true)
        }

        let part = Pattern.moviePart.firstMatch(in: base)
        let fromFile = clean(part.map { String(base[..<$0.range.lowerBound]) } ?? base)
        var movie = fromFile
        if let fromFolder, !fromFolder.title.isEmpty, fromFile.year == nil {
            // The folder has the year, or is the same title written more simply.
            let sameTitle = ShowName.related(fromFolder.title, fromFile.title)
            if fromFolder.year != nil || fromFile.title.isEmpty
                || (sameTitle && fromFolder.title.count < fromFile.title.count) {
                movie = fromFolder
            }
        }
        guard !movie.title.isEmpty else { return nil }
        return ParsedEpisode(showTitle: movie.title, showYear: movie.year, season: 1,
                             episode: part?.int(1) ?? 1, isMovie: true)
    }

    /// "The.Matrix.1999.1080p.BluRay" → ("The Matrix", 1999);
    /// "2001 A Space Odyssey (1968) [1080p]" → ("2001 A Space Odyssey", 1968).
    static func clean(_ raw: String) -> (title: String, year: Int?) {
        var text = Pattern.leadingTags.replace(in: raw, with: "").replacingOccurrences(of: "_", with: " ")
        // Dots between words are spaces, even when the name has some spaces too.
        if !text.contains(" ") || Pattern.innerDot.count(in: text) > 2 {
            text = Pattern.innerDot.replace(in: text, with: " ")
        }
        // Release details start at the first quality tag.
        let tag = Pattern.anyReleaseTag.firstMatch(in: text)?.range.lowerBound ?? text.endIndex
        var year: Int?
        var title = String(text[..<tag])
        // A year in brackets is the surest; otherwise the last one before the tags.
        if let match = Pattern.bracketedYear.firstMatch(in: text) ?? Pattern.lastYear.firstMatch(in: title),
           let before = match.string(1), let number = match.int(2), !ShowName.tidy(before).isEmpty {
            title = before
            year = number
        }
        title = Pattern.bracketed.replace(in: title, with: " ")
        title = ShowName.tidy(Pattern.edition.replace(in: ShowName.tidy(title), with: ""))
        if title == title.lowercased(), title.contains(where: \.isLetter) { title = title.capitalized }
        return (title, year)
    }
}

//
//  EpisodeParser.swift
//  Binge
//
//  Works out show, season and episode from where a file sits and what it's
//  called. Pure string work with no file access, so it's fully unit tested
//  (EpisodeParserTests).
//
//  Season and episode, first match wins:
//    1. The file name: S01E02, s1e2, S01.E02, S01E01E02 / S01E01-02 (double
//       episodes), 1x02, "Season 1 Episode 2".
//    2. An episode number in the file name ("Episode 2", "Ep 2", "E02",
//       "Part 2"), with the season from the nearest season folder ("Season 1",
//       "S01", "Series 1", "Specials" = season 0), or season 1 if there isn't one.
//    3. A file name starting with a number ("02 - Pilot.mkv"), only inside a
//       season folder.
//  Anything else returns nil and goes to Unsorted.
//
//  Extras: a file in an extras folder ("Extras", "Featurettes", "Interviews"…)
//  whose name doesn't give both a season and an episode is one of the show's
//  Specials, titled from its file name. It has no number of its own, so the
//  library numbers it (Library.numberExtras). The show is the folder the
//  extras folder is in. At the top of a library folder, that's the library
//  folder itself, but only if the file name starts with its name: otherwise
//  the library folder could just be "TV".
//
//  Show name, first that applies:
//    1. The nearest ordinary folder above the file, skipping season folders,
//       per-episode release folders and extras folders. "TV/The Office/Season 1/…"
//       gives "The Office".
//    2. A season-pack folder's name ("The.Office.S01.1080p" → "The Office"),
//       used instead of (1) when the two names have nothing in common, so a
//       category folder like "TV/Comedy/The Office Season 1/…" still gives
//       "The Office".
//    3. The file name before the episode marker ("The.Office.S01E02.mkv").
//    4. A release folder's name before its marker.
//    5. The library folder's own name (for a library folder that is one show).
//

import Foundation

/// What the parser found in one file's path.
struct ParsedEpisode: Equatable, Sendable {
    var showTitle: String
    var showYear: Int?
    var season: Int
    var episode: Int
    /// The last episode of a double episode (S01E01E02 → 2).
    var lastEpisode: Int?
    var episodeTitle: String?
    /// From an extras folder: a special with no number of its own (`episode` is 0).
    var isExtra = false
    /// A movie (see MovieParser): season 1, with `episode` its part number.
    var isMovie = false
}

enum EpisodeParser {

    /// Parses one file. `relativePath` is the path inside the library folder,
    /// e.g. "The Office/Season 2/The.Office.S02E03.mkv"; `libraryFolderName` is
    /// that folder's own name, e.g. "TV". Returns nil when there's no season and
    /// episode to be found (the file belongs in Unsorted).
    static func parse(_ relativePath: String, libraryFolderName: String) -> ParsedEpisode? {
        var folders = relativePath.split(separator: "/").map(String.init)
        guard let fileName = folders.popLast() else { return nil }
        let base = (fileName as NSString).deletingPathExtension

        // What the folders say, walking up from the file.
        var folderSeason: Int?
        var showFolder: String?
        var packShow: String?
        var releaseShow: String?
        var isInExtras = false
        walk: for name in folders.reversed() {
            switch classify(folder: name) {
            case .season(let number):
                if folderSeason == nil { folderSeason = number }
            case .seasonPack(let show, let number):
                if folderSeason == nil { folderSeason = number }
                if packShow == nil { packShow = show }
            case .release(let show):
                if releaseShow == nil { releaseShow = show }
            case .ignored:
                // "Extras/Season 1/…" is more likely the series called Extras.
                if folderSeason == nil, Pattern.extrasFolder.matches(name) { isInExtras = true }
            case .plain:
                showFolder = name
                break walk
            }
        }

        if isInExtras, Marker.full(in: base) == nil {
            var showName = packShow
            if let showFolder, packShow.map({ ShowName.related(showFolder, $0) }) ?? true { showName = showFolder }
            if showName == nil, ShowName.startsWith(libraryFolderName, base) { showName = libraryFolderName }
            if let showName {
                let show = ShowName.clean(showName)
                guard !show.title.isEmpty else { return nil }
                return ParsedEpisode(showTitle: show.title, showYear: show.year, season: 0, episode: 0,
                                     episodeTitle: EpisodeTitle.extra(base, showTitle: show.title), isExtra: true)
            }
        }

        // Season and episode.
        let season: Int
        let marker: Marker
        if let full = Marker.full(in: base) {
            marker = full
            season = full.season ?? 1
        } else if let numberOnly = Marker.episodeOnly(in: base) {
            marker = numberOnly
            season = folderSeason ?? 1
        } else if let folderSeason, let leading = Marker.leadingNumber(in: base) {
            marker = leading
            season = folderSeason
        } else {
            return nil
        }

        // Show name.
        let fromFileName = ShowName.clean(marker.before)
        let raw: String
        if let showFolder {
            if let packShow, !ShowName.related(showFolder, packShow) {
                raw = packShow
            } else {
                raw = showFolder
            }
        } else if let packShow {
            raw = packShow
        } else if !fromFileName.title.isEmpty {
            raw = marker.before
        } else if let releaseShow, !ShowName.clean(releaseShow).title.isEmpty {
            raw = releaseShow
        } else {
            raw = libraryFolderName
        }
        let show = ShowName.clean(raw)
        guard !show.title.isEmpty else { return nil }

        return ParsedEpisode(
            showTitle: show.title,
            showYear: show.year,
            season: season,
            episode: marker.episode,
            lastEpisode: marker.lastEpisode,
            episodeTitle: EpisodeTitle.clean(marker.after, showTitle: show.title)
        )
    }

    // MARK: - Folders

    enum FolderKind: Equatable {
        /// "Season 1", "S01", "Series 2", "Specials" (season 0).
        case season(Int)
        /// A whole season in one folder: "The.Office.S01.1080p", "Fargo Season 2".
        case seasonPack(show: String, season: Int)
        /// One episode's download folder: "The.Office.S01E01.720p.HDTV".
        case release(show: String)
        /// Extras, discs and the like, which never name the show.
        case ignored
        /// Anything else: probably the show's own folder.
        case plain
    }

    static func classify(folder name: String) -> FolderKind {
        if let marker = Marker.full(in: name) {
            return .release(show: marker.before)
        }
        if Pattern.specialsFolder.matches(name) {
            return .season(0)
        }
        if let match = Pattern.seasonFolder.firstMatch(in: name) ?? Pattern.shortSeasonFolder.firstMatch(in: name),
           let number = match.int(1) {
            return .season(number)
        }
        if let match = Pattern.seasonPackFolder.firstMatch(in: name) ?? Pattern.shortSeasonPackFolder.firstMatch(in: name),
           let show = match.string(1), let number = match.int(2),
           !ShowName.clean(show).title.isEmpty {
            return .seasonPack(show: show, season: number)
        }
        if Pattern.ignoredFolder.matches(name) {
            return .ignored
        }
        return .plain
    }
}

// MARK: - Episode markers

/// Where in a file name the season/episode numbers were, and what's around them.
struct Marker {
    var season: Int?
    var episode: Int
    var lastEpisode: Int?
    /// Text before the marker (often the show name).
    var before: String
    /// Text after the marker (often the episode title).
    var after: String

    /// S01E02, 1x02 or "Season 1 Episode 2": both numbers in the name.
    static func full(in name: String) -> Marker? {
        for pattern in [Pattern.sxe, Pattern.seasonEpisodeWords, Pattern.nxe] {
            guard let match = pattern.firstMatch(in: name),
                  let season = match.int(1), let episode = match.int(2) else { continue }
            // A double episode only counts if the second number follows on
            // closely; otherwise it's something else, like "S01E02-720p".
            var last: Int?
            var end = match.end(of: 2)
            if let second = match.int(3), second > episode, second - episode < 10 {
                last = second
                end = match.end(of: 3)
            }
            return Marker(season: season, episode: episode, lastEpisode: last,
                          before: String(name[..<match.range.lowerBound]),
                          after: String(name[end...]))
        }
        return nil
    }

    /// "Episode 2", "Ep.02", "E02", "Part 2": episode number only.
    static func episodeOnly(in name: String) -> Marker? {
        guard let match = Pattern.episodeOnly.firstMatch(in: name), let episode = match.int(1) else { return nil }
        return Marker(season: nil, episode: episode, lastEpisode: nil,
                      before: String(name[..<match.range.lowerBound]),
                      after: String(name[match.range.upperBound...]))
    }

    /// "02 - Pilot": a leading number, trusted only inside a season folder.
    static func leadingNumber(in name: String) -> Marker? {
        guard let match = Pattern.leadingNumber.firstMatch(in: name), let episode = match.int(1) else { return nil }
        return Marker(season: nil, episode: episode, lastEpisode: nil,
                      before: "", after: String(name[match.range.upperBound...]))
    }
}

// MARK: - Cleaning names

/// Turns folder and file-name fragments into show titles, and matches them up.
enum ShowName {

    /// "The.Office.US" → "The Office US"; "Doctor Who (2005)" → ("Doctor Who", 2005);
    /// "[Group] frieren - " → "Frieren". Leaves "Mr. Robot" alone.
    static func clean(_ raw: String) -> (title: String, year: Int?) {
        var text = Pattern.leadingTags.replace(in: raw, with: "")
        text = separatorsToSpaces(text)
        text = tidy(text)

        var year: Int?
        if let match = Pattern.trailingYear.firstMatch(in: text),
           let title = match.string(1), let number = match.int(2) {
            let trimmed = tidy(title)
            if !trimmed.isEmpty {
                text = trimmed
                year = number
            }
        }
        // All lower case (common in file names) reads better capitalised.
        if text == text.lowercased(), text.contains(where: \.isLetter) {
            text = text.capitalized
        }
        return (text, year)
    }

    /// The matching key for a show: "doctor who|2005". See `normalized`.
    /// A movie's starts "movie|", so Fargo the film isn't Fargo the series.
    static func key(title: String, year: Int?, isMovie: Bool = false) -> String {
        let base = (isMovie ? "movie|" : "") + normalized(title)
        guard let year else { return base }
        return "\(base)|\(year)"
    }

    /// Lower case, accents and punctuation dropped, "&" as "and":
    /// "The Office (US)" → "the office us", "Mr. Robot" → "mr robot".
    static func normalized(_ title: String) -> String {
        let folded = title
            .replacingOccurrences(of: "&", with: " and ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let kept = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    /// Whether two names are plausibly the same show: equal once normalised,
    /// or one is the other plus extra words ("The Office (US)" / "The Office").
    static func related(_ a: String, _ b: String) -> Bool {
        let first = normalized(clean(a).title)
        let second = normalized(clean(b).title)
        guard !first.isEmpty, !second.isEmpty else { return false }
        return first == second || first.hasPrefix(second + " ") || second.hasPrefix(first + " ")
    }

    /// Whether a file name starts with the show's name, as whole words.
    static func startsWith(_ show: String, _ fileName: String) -> Bool {
        let name = normalized(clean(show).title)
        let file = normalized(separatorsToSpaces(fileName))
        return !name.isEmpty && (file == name || file.hasPrefix(name + " "))
    }

    /// Dots and underscores are word separators in scene-style names with no
    /// spaces ("The.Office.US"). With spaces, dots are kept ("Mr. Robot").
    static func separatorsToSpaces(_ text: String) -> String {
        if text.contains(" ") {
            return text.replacingOccurrences(of: "_", with: " ")
        }
        return text.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
    }

    /// Collapses runs of spaces and trims separators from both ends, plus any
    /// bracket left dangling where a tag was cut off ("Rose (" → "Rose").
    static func tidy(_ text: String) -> String {
        let edges = CharacterSet(charactersIn: " -._:,")
        var result = text.split(separator: " ").joined(separator: " ").trimmingCharacters(in: edges)
        while let last = result.last, "([{".contains(last) {
            result = String(result.dropLast()).trimmingCharacters(in: edges)
        }
        while let first = result.first, ")]}".contains(first) {
            result = String(result.dropFirst()).trimmingCharacters(in: edges)
        }
        return result
    }
}

/// Episode titles from the text after the marker.
enum EpisodeTitle {
    /// "Show Extra - Pilot Commentary (Part 1)" → "Pilot Commentary (Part 1)".
    /// Falls back to the whole file name if nothing is left.
    static func extra(_ base: String, showTitle: String) -> String {
        var text = ShowName.separatorsToSpaces(base)
        if ShowName.startsWith(showTitle, base),
           let name = text.range(of: showTitle, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) {
            text = String(text[name.upperBound...])
        }
        text = Pattern.extraLabel.replace(in: text, with: "")
        return clean(text, showTitle: showTitle) ?? ShowName.tidy(base)
    }

    /// " - Diversity Day [1080p]" → "Diversity Day"; ".720p.HDTV.x264-GRP" → nil.
    static func clean(_ raw: String, showTitle: String) -> String? {
        let dotted = !raw.contains(" ")
        var text = ShowName.separatorsToSpaces(raw)
        // Cut at the first quality/codec tag; everything after is release info.
        let junk = dotted ? Pattern.anyReleaseTag : Pattern.strongReleaseTag
        if let match = junk.firstMatch(in: text) {
            text = String(text[..<match.range.lowerBound])
        }
        text = Pattern.bracketed.replace(in: text, with: " ")
        text = ShowName.tidy(text)
        guard !text.isEmpty,
              text.contains(where: \.isLetter),
              ShowName.normalized(text) != ShowName.normalized(showTitle) else { return nil }
        return text
    }
}

// MARK: - Regular expressions

/// A case-insensitive regular expression with simple helpers for capture groups.
struct Pattern: @unchecked Sendable {
    private let regex: NSRegularExpression

    init(_ pattern: String) {
        // The patterns are fixed text below; a typo fails the unit tests at once.
        regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    func firstMatch(in text: String) -> PatternMatch? {
        let range = NSRange(text.startIndex..., in: text)
        guard let result = regex.firstMatch(in: text, range: range) else { return nil }
        return PatternMatch(text: text, result: result)
    }

    func matches(_ text: String) -> Bool { firstMatch(in: text) != nil }

    func count(in text: String) -> Int {
        regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    func replace(in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    // Season and episode in a name. (?<![a-z0-9]) stops matches inside words
    // and longer numbers, so 1920x1080 and x264 don't look like 20x108 or 2x64.
    static let sxe = Pattern(#"(?<![a-z0-9])s(\d{1,4})[ ._-]?e(\d{1,3})(?:(?:[ ._-]?e|-)(\d{1,3}))?(?![0-9])"#)
    static let seasonEpisodeWords = Pattern(#"(?<![a-z0-9])season[ ._-]*(\d{1,4})[ ._-]*(?:episode|ep)[ ._-]*(\d{1,3})(?![0-9])"#)
    static let nxe = Pattern(#"(?<![a-z0-9])(\d{1,2})x(\d{2,3})(?:-(?:\d{1,2}x)?(\d{2,3}))?(?![0-9])"#)
    static let episodeOnly = Pattern(#"(?<![a-z0-9])(?:episode|ep|e|part|pt)[ ._-]*(\d{1,3})(?![0-9])"#)
    static let leadingNumber = Pattern(#"^\s*(\d{1,3})(?![0-9a-z])[ ._-]*"#)

    // Folders.
    static let specialsFolder = Pattern(#"^(?:season[ ._-]*)?specials?$"#)
    static let seasonFolder = Pattern(#"^(?:season|series|saison|staffel|temporada)[ ._-]*(\d{1,4})(?![0-9])"#)
    static let shortSeasonFolder = Pattern(#"^s(\d{1,4})(?![a-z0-9])"#)
    static let seasonPackFolder = Pattern(#"^(.+?)[ ._-]+(?:season|series|saison|staffel|temporada)[ ._-]*(\d{1,4})(?![0-9])"#)
    static let shortSeasonPackFolder = Pattern(#"^(.+?)[ ._-]+s(\d{1,2})(?![a-z0-9])"#)
    static let ignoredFolder = Pattern(#"^(?:extras?|featurettes?|behind[ ._-]the[ ._-]scenes|deleted[ ._-]scenes|interviews?|trailers?|bonus(?:[ ._-]features)?|shorts|subs|subtitles|(?:disc|disk|cd|dvd|vol|volume)[ ._-]*\d+)$"#)

    /// The ignored folders that hold extras, rather than parts of a season.
    static let extrasFolder = Pattern(#"^(?:extras?|featurettes?|behind[ ._-]the[ ._-]scenes|deleted[ ._-]scenes|interviews?|trailers?|bonus(?:[ ._-]features)?|shorts)$"#)

    // Names.
    /// "Extra - " at the start of an extra's title.
    static let extraLabel = Pattern(#"^[ ._-]*extras?\s*[-:]\s*"#)
    static let leadingTags = Pattern(#"^(?:\s*\[[^\]]*\]\s*)+"#)
    static let trailingYear = Pattern(#"^(.+?)[ ._-]*[(\[]?((?:19|20)\d{2})[)\]]?$"#)
    // Movies.
    static let moviePart = Pattern(#"[ ._-]*[(\[]?(?<![a-z0-9])(?:cd|disc|disk)[ ._-]?(\d)(?![0-9])[)\]]?"#)
    static let innerDot = Pattern(#"\.(?=\S)"#)
    static let bracketedYear = Pattern(#"^(.*?)[(\[]((?:19|20)\d{2})[)\]]"#)
    static let lastYear = Pattern(#"^(.+)(?<![0-9a-z])((?:19|20)\d{2})(?![0-9a-z])"#)
    static let edition = Pattern(#"[ (\[-]+(?:(?:the )?(?:final|extended|ultimate|director'?s|theatrical)[ ]?(?:cut|edition)?|unrated|remastered|restored|dc)[)\]]?$"#)
    static let bracketed = Pattern(#"\[[^\]]*\]|\(\s*\)"#)

    /// Tags that are never part of a title.
    static let strongReleaseTag = Pattern(#"(?<![a-z0-9])(?:\d{3,4}[pi]|4k|uhd|hdtv|pdtv|web[ -]?dl|web[ -]?rip|blu[ -]?ray|bdrip|brrip|bdremux|remux|dvdrip|hdrip|x264|x265|h[ .]?264|h[ .]?265|hevc|10bit)(?![a-z0-9])"#)
    /// Also these, but only in dotted scene names, where they can't be title words.
    static let anyReleaseTag = Pattern(#"(?<![a-z0-9])(?:\d{3,4}[pi]|4k|uhd|hdtv|pdtv|web[ -]?dl|web[ -]?rip|web|blu[ -]?ray|bdrip|brrip|bdremux|remux|dvdrip|dvd|hdrip|x264|x265|h[ .]?264|h[ .]?265|hevc|avc|xvid|divx|10bit|8bit|hdr10?|dv|aac(?:[ .]?2[ .]0)?|ac3|eac3|ddp?(?:[ .]?[257][ .]1)?|dts|truehd|atmos|proper|repack|internal|amzn|nf|dsnp|hmax|atvp|pcok|hulu)(?![a-z0-9])"#)
}

/// One regular-expression match, with its capture groups as strings or numbers.
struct PatternMatch {
    let text: String
    let result: NSTextCheckingResult

    var range: Range<String.Index> { Range(result.range, in: text)! }

    func string(_ group: Int) -> String? {
        guard group < result.numberOfRanges, let range = Range(result.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    func int(_ group: Int) -> Int? { string(group).flatMap { Int($0) } }

    /// Where a capture group ends (or the whole match, if the group didn't take part).
    func end(of group: Int) -> String.Index {
        guard group < result.numberOfRanges, let range = Range(result.range(at: group), in: text) else {
            return self.range.upperBound
        }
        return range.upperBound
    }
}

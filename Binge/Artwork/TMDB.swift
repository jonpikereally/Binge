//
//  TMDB.swift
//  Binge
//
//  Talking to TMDB (The Movie Database, themoviedb.org) for posters and
//  episode stills. Only four calls are used:
//
//    GET /3/authentication              is the key good? (Settings → Save Key)
//    GET /3/search/tv?query=…           find a show by name
//    GET /3/search/movie?query=…        find a movie by name
//    GET /3/tv/{id}/season/{n}          a season's episodes, with still paths
//
//  and images come from image.tmdb.org/t/p/{size}{path}.
//
//  Either kind of TMDB key works: an "API Key" (v3, 32 hex characters, sent as
//  ?api_key=) or an "API Read Access Token" (v4, a long token starting "eyJ",
//  sent as an Authorization: Bearer header). The key never appears in error
//  details or logs.
//
//  TMDBMatcher picks the right show from the search results, using the year
//  and country in the folder name ("Doctor Who (2005)", "The Office (US)").
//

import Foundation

// MARK: - Where TMDB is

/// TMDB's addresses. Starting Binge with `-TMDBTestServer http://127.0.0.1:8799`
/// sends every TMDB request (API and images) to a stand-in server instead,
/// for testing without a real key.
struct TMDBEndpoints: Sendable, Equatable {
    /// Ends in /3/.
    var api: URL
    /// Ends in /t/p/; a size and the image path go after it.
    var images: URL

    static let live = TMDBEndpoints(api: URL(string: "https://api.themoviedb.org/3/")!,
                                    images: URL(string: "https://image.tmdb.org/t/p/")!)

    static var current: TMDBEndpoints {
        guard let server = UserDefaults.standard.string(forKey: "TMDBTestServer"),
              let base = URL(string: server), base.scheme != nil else { return .live }
        return TMDBEndpoints(api: base.appending(path: "3/"), images: base.appending(path: "t/p/"))
    }
}

// MARK: - What can go wrong

enum TMDBError: Error, Equatable, Sendable {
    /// HTTP 401: the key is wrong or revoked (BG-501).
    case keyRejected(String)
    /// No connection, DNS failure, timeout (BG-502).
    case unreachable(String)
    /// Any other status (429, 5xx…) or a reply that didn't decode (BG-503).
    case unexpectedReply(String)

    var code: ErrorCode {
        switch self {
        case .keyRejected: .tmdbKeyRejected
        case .unreachable: .tmdbUnreachable
        case .unexpectedReply: .tmdbUnexpectedReply
        }
    }

    var detail: String {
        switch self {
        case .keyRejected(let detail), .unreachable(let detail), .unexpectedReply(let detail): detail
        }
    }

    var bingeError: BingeError { BingeError(code, detail: detail) }
}

// MARK: - Replies

/// One show in TMDB's search results.
struct TMDBShow: Decodable, Equatable, Sendable {
    let id: Int
    let name: String
    var originalName: String?
    var firstAirDate: String?
    var posterPath: String?
    var originCountry: [String]?

    /// The year it first aired, from "2005-03-26".
    var year: Int? { firstAirDate.flatMap { Int($0.prefix(4)) } }
}

private struct SearchReply: Decodable {
    let results: [TMDBShow]
}

private struct MovieSearchReply: Decodable {
    struct Movie: Decodable {
        let id: Int
        let title: String
        var originalTitle: String?
        var releaseDate: String?
        var posterPath: String?
    }
    let results: [Movie]
}

private struct SeasonReply: Decodable {
    struct Episode: Decodable {
        let episodeNumber: Int
        let stillPath: String?
    }
    let episodes: [Episode]
}

private struct MessageReply: Decodable {
    let statusMessage: String?
}

// MARK: - The client

struct TMDBClient: Sendable {
    /// The API key or read access token from Settings → Artwork.
    let credential: String
    var endpoints: TMDBEndpoints = .current
    var session: URLSession = .shared

    /// Read access tokens (v4) are JWTs, which always start "eyJ".
    var usesBearerToken: Bool { credential.hasPrefix("eyJ") }

    /// A GET request for an API path such as "search/tv".
    func request(_ path: String, _ query: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(url: endpoints.api.appending(path: path), resolvingAgainstBaseURL: false)!
        var items = query
        if !usesBearerToken { items.append(URLQueryItem(name: "api_key", value: credential)) }
        components.queryItems = items.isEmpty ? nil : items
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if usesBearerToken { request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Succeeds if TMDB accepts the key.
    func checkKey() async throws {
        _ = try await get(request("authentication"), what: "Checking the key")
    }

    /// Shows whose name matches, most relevant first.
    func searchShows(_ query: String) async throws -> [TMDBShow] {
        let data = try await get(request("search/tv", [URLQueryItem(name: "query", value: query),
                                                       URLQueryItem(name: "include_adult", value: "false")]),
                                 what: "Searching for “\(query)”")
        return try decode(SearchReply.self, from: data, what: "search results").results
    }

    /// Movies whose name matches, most relevant first, in the same form as shows.
    func searchMovies(_ query: String) async throws -> [TMDBShow] {
        let data = try await get(request("search/movie", [URLQueryItem(name: "query", value: query),
                                                          URLQueryItem(name: "include_adult", value: "false")]),
                                 what: "Searching movies for “\(query)”")
        return try decode(MovieSearchReply.self, from: data, what: "movie search results").results.map {
            TMDBShow(id: $0.id, name: $0.title, originalName: $0.originalTitle, firstAirDate: $0.releaseDate,
                     posterPath: $0.posterPath)
        }
    }

    /// Each episode's still path in a season, by episode number. Empty when
    /// TMDB doesn't have that season.
    func stills(showID: Int, season: Int) async throws -> [Int: String] {
        guard let data = try await get(request("tv/\(showID)/season/\(season)"),
                                       what: "Season \(season) of show \(showID)", missingIsEmpty: true) else {
            return [:]
        }
        let reply = try decode(SeasonReply.self, from: data, what: "season details")
        var stills: [Int: String] = [:]
        for episode in reply.episodes {
            if let path = episode.stillPath, !path.isEmpty { stills[episode.episodeNumber] = path }
        }
        return stills
    }

    /// An image's bytes. `size` is one of TMDB's sizes: "w500", "original"…
    func image(_ path: String, size: String) async throws -> Data {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var request = URLRequest(url: endpoints.images.appending(path: size).appending(path: trimmed), timeoutInterval: 30)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return try await get(request, what: "Image \(path)")
    }

    // MARK: Plumbing

    private func get(_ request: URLRequest, what: String) async throws -> Data {
        try await get(request, what: what, missingIsEmpty: false)!
    }

    /// Fetches and checks the status. Nil only for a 404 when `missingIsEmpty`.
    private func get(_ request: URLRequest, what: String, missingIsEmpty: Bool) async throws -> Data? {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw TMDBError.unreachable("\(what): \(error.localizedDescription) (URLError \(error.code.rawValue))")
        } catch {
            throw TMDBError.unreachable("\(what): \(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw TMDBError.unexpectedReply("\(what): the reply wasn't HTTP")
        }
        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            throw TMDBError.keyRejected("\(what): HTTP 401\(Self.message(in: data))")
        case 404 where missingIsEmpty:
            return nil
        default:
            throw TMDBError.unexpectedReply("\(what): HTTP \(http.statusCode)\(Self.message(in: data))")
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data, what: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw TMDBError.unexpectedReply("Couldn't read the \(what): \(error)")
        }
    }

    /// TMDB's own explanation, e.g. " — Invalid API key: You must be granted a valid key."
    private static func message(in data: Data) -> String {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let text = (try? decoder.decode(MessageReply.self, from: data))?.statusMessage, !text.isEmpty else {
            return ""
        }
        return " — \(text)"
    }
}

// MARK: - Picking the right show

enum TMDBMatcher {
    /// Country words a folder name might end with, and TMDB's code for each.
    private static let countries = ["US": "US", "UK": "GB", "GB": "GB", "AU": "AU", "CA": "CA", "NZ": "NZ", "IE": "IE"]

    /// What to search for: "The Office (US)" → ("The Office", "US");
    /// "The Office UK" → ("The Office", "GB"); "Doctor Who" → ("Doctor Who", nil).
    static func searchTerms(title: String) -> (query: String, country: String?) {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if let match = trimmed.wholeMatch(of: /(.+?)\s*\(([A-Za-z]{2})\)/),
           let country = countries[String(match.2).uppercased()] {
            return (String(match.1), country)
        }
        if let match = trimmed.wholeMatch(of: /(.+\S)\s+([A-Z]{2})/), let country = countries[String(match.2)] {
            return (String(match.1), country)
        }
        return (trimmed, nil)
    }

    /// The result that best fits, or nil if none is plausibly the same show.
    /// A result has to have the same name, ignoring case, accents and
    /// punctuation, or a name that starts the same way and the same year
    /// ("Star Trek (1966)" → "Star Trek: The Original Series"). A wrong
    /// poster is worse than a frame from the file, so "Home Videos" doesn't
    /// match a show called "Home". Among the candidates, the right year
    /// counts most, then the right country, then the exact name, then
    /// TMDB's own order.
    static func best(_ results: [TMDBShow], query: String, year: Int?, country: String?) -> TMDBShow? {
        let wanted = compact(query)
        guard !wanted.isEmpty else { return nil }

        var best: (show: TMDBShow, score: Int)?
        for show in results {
            let names = [show.name, show.originalName].compactMap { $0 }.map(compact).filter { !$0.isEmpty }
            let exact = names.contains(wanted)
            let sameStart = names.contains { $0.hasPrefix(wanted) || wanted.hasPrefix($0) }
            let sameYear = year != nil && show.year == year
            guard exact || (sameStart && sameYear) else { continue }

            var score = exact ? 2 : 0
            if let year, let aired = show.year {
                score += aired == year ? 8 : abs(aired - year) == 1 ? 4 : 0
            }
            if let country, show.originCountry?.contains(country) == true {
                score += 3
            }
            if best == nil || score > best!.score { best = (show, score) }
        }
        return best?.show
    }

    /// "Marvel's Agents of S.H.I.E.L.D." → "marvelsagentsofshield".
    static func compact(_ name: String) -> String {
        let folded = name
            .replacingOccurrences(of: "&", with: "and")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}

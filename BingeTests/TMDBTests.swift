//
//  TMDBTests.swift
//  BingeTests
//
//  The TMDB client against a stand-in server (TMDBStub): how each kind of
//  key is sent, reading replies, and which error code each failure gets.
//  Then TMDBMatcher: picking the right show from search results.
//

import Foundation
import Testing
@testable import Binge

@Suite
struct TMDBClientTests {
    private let v3Key = "0123456789abcdef0123456789abcdef"
    private let v4Token = "eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiJ0ZXN0In0.c2lnbmF0dXJl"

    private func client(_ key: String, _ stub: TMDBStub) -> TMDBClient {
        TMDBClient(credential: key, endpoints: stub.endpoints, session: stub.session)
    }

    @Test func anAPIKeyGoesInTheAddress() throws {
        let stub = TMDBStub { _ in TMDBStub.json("{}") }
        let request = client(v3Key, stub).request("search/tv", [URLQueryItem(name: "query", value: "Doctor Who")])
        let url = try #require(request.url)
        #expect(url.path() == "/3/search/tv")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "api_key", value: v3Key)))
        #expect(items.contains(URLQueryItem(name: "query", value: "Doctor Who")))
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aReadAccessTokenGoesInTheHeader() throws {
        let stub = TMDBStub { _ in TMDBStub.json("{}") }
        let request = client(v4Token, stub).request("authentication")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(v4Token)")
        #expect(request.url?.query() == nil)
    }

    @Test func checksTheKeyWithTMDB() async throws {
        let stub = TMDBStub { _ in TMDBStub.json(#"{"success":true,"status_code":1}"#) }
        try await client(v4Token, stub).checkKey()
        #expect(stub.paths == ["/3/authentication"])
        #expect(stub.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer \(v4Token)")
    }

    @Test func readsSearchResults() async throws {
        let stub = TMDBStub { _ in
            TMDBStub.json("""
            {"page":1,"results":[
              {"id":57243,"name":"Doctor Who","original_name":"Doctor Who","first_air_date":"2005-03-26",
               "poster_path":"/dw.jpg","origin_country":["GB"],"popularity":99.1},
              {"id":121,"name":"Doctor Who","first_air_date":"1963-11-23","poster_path":null}
            ],"total_results":2}
            """)
        }
        let shows = try await client(v3Key, stub).searchShows("Doctor Who")
        #expect(shows.map(\.id) == [57243, 121])
        #expect(shows[0].year == 2005)
        #expect(shows[0].posterPath == "/dw.jpg")
        #expect(shows[0].originCountry == ["GB"])
        #expect(shows[1].posterPath == nil)
    }

    @Test func readsASeasonsStillsSkippingEpisodesWithout() async throws {
        let stub = TMDBStub { _ in
            TMDBStub.json("""
            {"season_number":1,"episodes":[
              {"episode_number":1,"name":"Rose","still_path":"/rose.jpg"},
              {"episode_number":2,"name":"The End of the World","still_path":null},
              {"episode_number":3,"name":"The Unquiet Dead","still_path":""}
            ]}
            """)
        }
        let stills = try await client(v3Key, stub).stills(showID: 57243, season: 1)
        #expect(stills == [1: "/rose.jpg"])
        #expect(stub.paths == ["/3/tv/57243/season/1"])
    }

    @Test func aSeasonTMDBDoesntHaveHasNoStills() async throws {
        let stub = TMDBStub { _ in TMDBStub.notFound }
        let stills = try await client(v3Key, stub).stills(showID: 57243, season: 99)
        #expect(stills.isEmpty)
    }

    @Test func downloadsImagesFromTheImageServer() async throws {
        let jpeg = testJPEG(width: 20, height: 30)
        let stub = TMDBStub { _ in (200, jpeg) }
        let data = try await client(v3Key, stub).image("/dw.jpg", size: "w500")
        #expect(data == jpeg)
        #expect(stub.paths == ["/t/p/w500/dw.jpg"])
    }

    @Test func aRejectedKeyIsBG501WithoutTheKeyInTheDetails() async throws {
        let stub = TMDBStub { _ in TMDBStub.rejected }
        let error = await #expect(throws: TMDBError.self) {
            try await client(v3Key, stub).checkKey()
        }
        #expect(error?.code == .tmdbKeyRejected)
        #expect(error?.bingeError.code.rawValue == "BG-501")
        #expect(error?.detail.contains("Invalid API key") == true)
        #expect(error?.detail.contains(v3Key) == false)
    }

    @Test func noConnectionIsBG502() async throws {
        let stub = TMDBStub { _ in throw URLError(.notConnectedToInternet) }
        let error = await #expect(throws: TMDBError.self) {
            _ = try await client(v3Key, stub).searchShows("Severance")
        }
        #expect(error?.code == .tmdbUnreachable)
        #expect(error?.detail.contains(v3Key) == false)
    }

    @Test func aServerErrorIsBG503() async throws {
        let stub = TMDBStub { _ in TMDBStub.json("oops", status: 500) }
        let error = await #expect(throws: TMDBError.self) {
            _ = try await client(v3Key, stub).searchShows("Severance")
        }
        #expect(error?.code == .tmdbUnexpectedReply)
        #expect(error?.detail.contains("HTTP 500") == true)
        #expect(error?.detail.contains(v3Key) == false)
    }

    @Test func aReplyThatDoesntReadIsBG503() async throws {
        let stub = TMDBStub { _ in TMDBStub.json(#"{"results":"nope"}"#) }
        let error = await #expect(throws: TMDBError.self) {
            _ = try await client(v3Key, stub).searchShows("Severance")
        }
        #expect(error?.code == .tmdbUnexpectedReply)
    }

    @Test func eachErrorCodeIsInTheCatalog() {
        for code in [ErrorCode.tmdbKeyRejected, .tmdbUnreachable, .tmdbUnexpectedReply,
                     .artworkSaveFailed, .keychainSaveFailed, .keychainReadFailed] {
            #expect(!code.title.isEmpty)
            #expect(!code.meaning.isEmpty)
            #expect(!code.fix.isEmpty)
        }
    }
}

@Suite
struct TMDBMatcherTests {
    private func show(_ id: Int, _ name: String, _ date: String?, country: String? = nil, original: String? = nil) -> TMDBShow {
        TMDBShow(id: id, name: name, originalName: original, firstAirDate: date, posterPath: "/\(id).jpg",
                 originCountry: country.map { [$0] })
    }

    private var doctorWho: [TMDBShow] {
        [show(121, "Doctor Who", "1963-11-23", country: "GB"),
         show(57243, "Doctor Who", "2005-03-26", country: "GB"),
         show(239770, "Doctor Who", "2023-11-25", country: "GB")]
    }

    private var office: [TMDBShow] {
        [show(2996, "The Office", "2001-07-09", country: "GB"),
         show(2316, "The Office", "2005-03-24", country: "US")]
    }

    @Test func searchTermsTakeTheCountryOffTheName() {
        #expect(TMDBMatcher.searchTerms(title: "The Office (US)") == ("The Office", "US"))
        #expect(TMDBMatcher.searchTerms(title: "The Office (UK)") == ("The Office", "GB"))
        #expect(TMDBMatcher.searchTerms(title: "The Office UK") == ("The Office", "GB"))
        #expect(TMDBMatcher.searchTerms(title: "Doctor Who") == ("Doctor Who", nil))
        // Two capitals that aren't a country stay in the name.
        #expect(TMDBMatcher.searchTerms(title: "Agents of SHIELD XY") == ("Agents of SHIELD XY", nil))
    }

    @Test func theYearPicksTheRightDoctorWho() {
        #expect(TMDBMatcher.best(doctorWho, query: "Doctor Who", year: 2005, country: nil)?.id == 57243)
        #expect(TMDBMatcher.best(doctorWho, query: "Doctor Who", year: 1963, country: nil)?.id == 121)
        // A year out (the folder says when the season you have aired) still wins.
        #expect(TMDBMatcher.best(doctorWho, query: "Doctor Who", year: 2006, country: nil)?.id == 57243)
        // No year: TMDB's own order.
        #expect(TMDBMatcher.best(doctorWho, query: "Doctor Who", year: nil, country: nil)?.id == 121)
    }

    @Test func theCountryPicksTheRightOffice() {
        #expect(TMDBMatcher.best(office, query: "The Office", year: nil, country: "US")?.id == 2316)
        #expect(TMDBMatcher.best(office, query: "The Office", year: nil, country: "GB")?.id == 2996)
    }

    @Test func aDifferentShowIsNoMatch() {
        let results = [show(1, "Home", "2019-01-01"), show(2, "America's Funniest Home Videos", "1989-11-26")]
        #expect(TMDBMatcher.best(results, query: "Home Videos", year: nil, country: nil) == nil)
        #expect(TMDBMatcher.best([], query: "Severance", year: nil, country: nil) == nil)
    }

    @Test func aLongerNameNeedsTheSameYear() {
        let results = [show(253, "Star Trek: The Original Series", "1966-09-08", original: "Star Trek")]
        #expect(TMDBMatcher.best(results, query: "Star Trek", year: 1966, country: nil)?.id == 253)
        let renamed = [show(253, "Star Trek: The Original Series", "1966-09-08")]
        #expect(TMDBMatcher.best(renamed, query: "Star Trek", year: 1966, country: nil)?.id == 253)
        #expect(TMDBMatcher.best(renamed, query: "Star Trek", year: nil, country: nil) == nil)
        #expect(TMDBMatcher.best(renamed, query: "Star Trek", year: 2009, country: nil) == nil)
    }

    @Test func punctuationCaseAndAccentsDontMatter() {
        let results = [show(1403, "Marvel's Agents of S.H.I.E.L.D.", "2013-09-24")]
        #expect(TMDBMatcher.best(results, query: "Marvels Agents of SHIELD", year: nil, country: nil)?.id == 1403)
        #expect(TMDBMatcher.best([show(60572, "Pokémon", "1997-04-01")], query: "pokemon", year: nil, country: nil)?.id == 60572)
        #expect(TMDBMatcher.compact("Mr. & Mrs. Smith") == "mrandmrssmith")
    }
}

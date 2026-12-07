//
//  TrackMatcherTests.swift
//  BingeTests
//
//  How a show's remembered audio or subtitle choice is found again in the
//  next episode's file, whose tracks can be numbered and ordered differently.
//

import Testing
@testable import Binge

struct TrackMatcherTests {
    /// Tracks numbered 1, 2, 3… in the order given.
    private func tracks(_ names: String...) -> [MediaTrack] {
        names.enumerated().map { MediaTrack(id: Int32($0.offset + 1), name: $0.element) }
    }

    @Test func theSameNameWins() {
        let list = tracks("Track 1 - [English]", "Commentary - [English]")
        #expect(TrackMatcher.match("Commentary - [English]", in: list)?.id == 2)
    }

    @Test func aRealTitleMatchesWhateverItsLanguage() {
        let list = tracks("Main - [English]", "Commentary")
        #expect(TrackMatcher.match("Commentary - [French]", in: list)?.name == "Commentary")
    }

    @Test func otherwiseTheLanguageDecides() {
        // VLC makes up "Track N" titles by position, so the same Japanese
        // track can be "Track 3" in one file and "Track 2" in the next.
        let list = tracks("Track 1 - [English]", "Track 2 - [Japanese]")
        #expect(TrackMatcher.match("Track 3 - [Japanese]", in: list)?.id == 2)
    }

    @Test func noMatchLeavesVLCsChoice() {
        let list = tracks("Track 1 - [English]")
        #expect(TrackMatcher.match("Track 1 - [German]", in: list) == nil,
                "Same made-up title, different language: not a match")
        #expect(TrackMatcher.match("Commentary", in: list) == nil)
        #expect(TrackMatcher.match("Anything", in: []) == nil)
    }

    @Test func splittingANameIntoTitleAndLanguage() {
        let commentary = TrackMatcher.parts(of: "Commentary - [French]")
        #expect(commentary.title == "commentary")
        #expect(commentary.language == "french")

        let madeUp = TrackMatcher.parts(of: "Track 2 - [English]")
        #expect(madeUp.title == nil, "VLC's made-up titles don't count")
        #expect(madeUp.language == "english")

        #expect(TrackMatcher.parts(of: "Subtitle 1").title == nil)
        #expect(TrackMatcher.parts(of: "Signs & Songs").title == "signs & songs")
        #expect(TrackMatcher.parts(of: "Signs & Songs").language == nil)
    }
}

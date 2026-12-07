//
//  ProgressRulesTests.swift
//  BingeTests
//
//  The watched threshold and resume rules on their own, with no database or
//  player: when an episode counts as watched, what gets saved, and where it
//  resumes.
//

import Foundation
import Testing
@testable import Binge

private func minutes(_ m: Double) -> Int { Int(m * 60_000) }

struct ProgressRulesTests {
    let rules = ProgressRules.standard
    let hourLong = minutes(45)    // 92 % is 41:24, 2 minutes left is 43:00
    let sitcom = minutes(22)      // 92 % is 20:14.4, 2 minutes left is 20:00

    // MARK: Watched

    @Test func watchedAt92Percent() {
        #expect(rules.countsAsWatched(positionMs: minutes(41.4), durationMs: hourLong))
        #expect(!rules.countsAsWatched(positionMs: minutes(41.4) - 1, durationMs: hourLong))
    }

    @Test func watchedInTheLastTwoMinutesWhenThatComesFirst() {
        #expect(rules.countsAsWatched(positionMs: minutes(20), durationMs: sitcom))
        #expect(!rules.countsAsWatched(positionMs: minutes(20) - 1_000, durationMs: sitcom))
    }

    @Test func shortVideosNeedHalfPlayedForTheMinutesRule() {
        let clip = minutes(3)
        #expect(!rules.countsAsWatched(positionMs: minutes(1.2), durationMs: clip), "2 minutes left, but only 40 % played")
        #expect(rules.countsAsWatched(positionMs: minutes(1.5), durationMs: clip))
    }

    @Test func unknownLengthOnlyCountsAtTheEnd() {
        #expect(!rules.countsAsWatched(positionMs: minutes(40), durationMs: 0))
        #expect(rules.countsAsWatched(positionMs: minutes(40), durationMs: 0, reachedEnd: true))
    }

    @Test func positionsPastTheEndAreClamped() {
        #expect(rules.countsAsWatched(positionMs: hourLong + 5_000, durationMs: hourLong))
        #expect(!rules.countsAsWatched(positionMs: -5_000, durationMs: hourLong))
    }

    @Test func settingsChangeTheThreshold() {
        let strict = ProgressRules(watchedPercent: 100, watchedMinutesLeft: 0)
        #expect(!strict.countsAsWatched(positionMs: sitcom - 1_000, durationMs: sitcom))
        #expect(strict.countsAsWatched(positionMs: sitcom, durationMs: sitcom))

        let early = ProgressRules(watchedPercent: 80, watchedMinutesLeft: 5)
        #expect(early.countsAsWatched(positionMs: minutes(36), durationMs: hourLong), "80 % of 45 minutes")
        #expect(early.countsAsWatched(positionMs: minutes(17), durationMs: sitcom), "5 minutes left")
        #expect(!early.countsAsWatched(positionMs: minutes(16.9), durationMs: sitcom))
    }

    // MARK: What gets saved

    @Test func savesWhereYouStopped() {
        let saved = rules.record(positionMs: minutes(12.5), durationMs: hourLong)
        #expect(saved.resumeMs == minutes(12.5))
        #expect(!saved.finished)
    }

    @Test func theFirstTenSecondsArentWorthResuming() {
        #expect(rules.record(positionMs: 9_999, durationMs: hourLong).resumeMs == 0)
        #expect(rules.record(positionMs: 10_000, durationMs: hourLong).resumeMs == 10_000)
    }

    @Test func finishingClearsThePosition() {
        let saved = rules.record(positionMs: minutes(44), durationMs: hourLong)
        #expect(saved.finished)
        #expect(saved.resumeMs == 0, "Watched episodes start from the beginning next time")

        let ranOut = rules.record(positionMs: 0, durationMs: 0, reachedEnd: true)
        #expect(ranOut.finished)
        #expect(ranOut.resumeMs == 0)
    }

    // MARK: Resuming

    @Test func resumesFromTheSavedPosition() {
        #expect(rules.resumePoint(positionMs: minutes(12.5), durationMs: hourLong) == minutes(12.5))
        #expect(rules.resumePoint(positionMs: minutes(12.5), durationMs: 0) == minutes(12.5), "Length not known yet")
    }

    @Test func startsFromTheBeginningWhenThereIsNothingToResume() {
        #expect(rules.resumePoint(positionMs: 0, durationMs: hourLong) == 0)
        #expect(rules.resumePoint(positionMs: 4_000, durationMs: hourLong) == 0)
        #expect(rules.resumePoint(positionMs: hourLong, durationMs: hourLong) == 0)
    }

    // MARK: Settings storage

    @Test func readsSettingsAndKeepsThemInRange() throws {
        let suite = "BingeTests.ProgressRules.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(ProgressRules(defaults: defaults) == .standard, "Nothing set: the defaults")

        defaults.set(85, forKey: ProgressRules.percentKey)
        defaults.set(4, forKey: ProgressRules.minutesKey)
        #expect(ProgressRules(defaults: defaults) == ProgressRules(watchedPercent: 85, watchedMinutesLeft: 4))

        defaults.set(20, forKey: ProgressRules.percentKey)
        defaults.set(99, forKey: ProgressRules.minutesKey)
        #expect(ProgressRules(defaults: defaults) == ProgressRules(watchedPercent: 50, watchedMinutesLeft: 10))
    }
}

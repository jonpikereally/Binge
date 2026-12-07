//
//  ProgressRules.swift
//  Binge
//
//  When an episode counts as watched, and where it resumes from. Plain values
//  with no database or player in them, so BingeTests can check every rule.
//
//  Watched: once `watchedPercent` of it has played (default 92 %), or once only
//  `watchedMinutesLeft` minutes are left (default 2), whichever comes first.
//  The minutes rule needs at least half the video played, so a three-minute
//  extra isn't marked watched the moment it starts. Playing to the very end
//  always counts, even when the length is unknown.
//
//  Resume: from where you stopped, unless that was in the first 10 seconds
//  (then from the start). A finished episode starts from the beginning again.
//
//  Both numbers are settings (Settings → Playback), stored in UserDefaults.
//

import Foundation

struct ProgressRules: Equatable, Sendable {
    /// Watched once this much of the video has played, in percent.
    var watchedPercent: Int
    /// …or once only this many minutes are left. 0 turns this rule off.
    var watchedMinutesLeft: Int

    static let standard = ProgressRules(watchedPercent: 92, watchedMinutesLeft: 2)

    /// The ranges the settings allow.
    static let percentRange = 50...100
    static let minutesRange = 0...10

    /// Positions before this aren't worth resuming from: you'd only lose a few seconds.
    static let minimumResumeMs = 10_000

    // MARK: - Settings

    static let percentKey = "progress.watchedPercent"
    static let minutesKey = "progress.watchedMinutesLeft"

    /// The rules as set in Settings → Playback, kept within range.
    static var current: ProgressRules { ProgressRules(defaults: .standard) }

    init(watchedPercent: Int, watchedMinutesLeft: Int) {
        self.watchedPercent = watchedPercent
        self.watchedMinutesLeft = watchedMinutesLeft
    }

    /// Reads the settings, using the standard rules for anything unset.
    init(defaults: UserDefaults) {
        let percent = defaults.object(forKey: Self.percentKey) as? Int ?? Self.standard.watchedPercent
        let minutes = defaults.object(forKey: Self.minutesKey) as? Int ?? Self.standard.watchedMinutesLeft
        self.watchedPercent = percent.clamped(to: Self.percentRange)
        self.watchedMinutesLeft = minutes.clamped(to: Self.minutesRange)
    }

    // MARK: - The rules

    /// Whether stopping at `positionMs` of a `durationMs`-long video counts as
    /// having watched it. `reachedEnd` is true when playback ran to the end.
    func countsAsWatched(positionMs: Int, durationMs: Int, reachedEnd: Bool = false) -> Bool {
        if reachedEnd { return true }
        guard durationMs > 0 else { return false }
        let position = positionMs.clamped(to: 0...durationMs)

        // Integer maths, so 92 % of a 45-minute episode is exact.
        if position * 100 >= durationMs * watchedPercent { return true }

        let remaining = durationMs - position
        let pastHalfway = position * 2 >= durationMs
        return pastHalfway && remaining <= watchedMinutesLeft * 60_000
    }

    /// What to store after playing to `positionMs`: where to resume next time
    /// (0 = the start) and whether it now counts as watched.
    func record(positionMs: Int, durationMs: Int, reachedEnd: Bool = false) -> (resumeMs: Int, finished: Bool) {
        if countsAsWatched(positionMs: positionMs, durationMs: durationMs, reachedEnd: reachedEnd) {
            return (0, true)
        }
        return (positionMs >= Self.minimumResumeMs ? positionMs : 0, false)
    }

    /// Where playback should start for an episode saved at `positionMs`.
    func resumePoint(positionMs: Int, durationMs: Int) -> Int {
        guard positionMs >= Self.minimumResumeMs else { return 0 }
        if durationMs > 0 && positionMs >= durationMs { return 0 }
        return positionMs
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

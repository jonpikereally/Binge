//
//  HomeRows.swift
//  Binge
//
//  What goes in the home screen's rows, worked out from the library. Kept
//  apart from the views so HomeRowsTests can check every rule.
//
//  Continue Watching  episodes you're partway through, most recently played first.
//
//  Next Up            for each show you've started, the first unwatched episode
//                     after the furthest one you've watched (in season and
//                     episode order, so rewatching an early episode doesn't send
//                     you back). Specials (season 0) are left out: they're
//                     extras, not the next episode. A show is skipped when that
//                     episode is already in Continue Watching, or when you're
//                     caught up. Shows you touched most recently come first.
//
//  Movies are in Continue Watching like anything else, but only in Next Up
//  when they're split into parts and you've watched the first.
//
//  Only episodes whose files were there at the last scan count. Episodes on
//  a NAS that's off still appear, marked unavailable.
//

import Foundation

@MainActor
enum HomeRows {
    /// The most cards a row shows.
    nonisolated static let rowLimit = 20

    /// Episodes you're partway through, most recently played first.
    static func continueWatching(from episodes: [Episode], limit: Int = rowLimit) -> [Episode] {
        let inProgress = episodes.filter { !$0.isMissing && $0.isInProgress }
        let sorted = inProgress.sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
        return Array(sorted.prefix(limit))
    }

    /// Next Up, given every episode you've watched: only their shows can have
    /// one, so the rest of a big library needn't be looked at.
    static func nextUp(after watched: [Episode], limit: Int = rowLimit) -> [Episode] {
        let shows = Dictionary(watched.compactMap(\.show).map { ($0.persistentModelID, $0) }, uniquingKeysWith: { a, _ in a })
        return nextUp(from: Array(shows.values), limit: limit)
    }

    /// The next episode of each show you've started, most recent show first.
    static func nextUp(from shows: [Show], limit: Int = rowLimit) -> [Episode] {
        let candidates = shows.compactMap { show -> (episode: Episode, activity: Date)? in
            guard let next = nextEpisode(in: show) else { return nil }
            let activity = show.episodes.compactMap(\.lastActivity).max() ?? .distantPast
            return (next, activity)
        }
        let sorted = candidates.sorted { $0.activity > $1.activity }
        return Array(sorted.prefix(limit).map(\.episode))
    }

    /// The first unwatched episode after the furthest one you've watched.
    /// Nil when you haven't watched any of the show, when that episode is in
    /// progress (it's in Continue Watching), or when you're caught up.
    static func nextEpisode(in show: Show) -> Episode? {
        // Not sorted: Home asks this of every show you've started, each time
        // progress is saved, and sorting hundreds of episodes takes a while.
        let regular = show.episodes.filter { ($0.season ?? 0) > 0 && !$0.isMissing }
        guard let furthest = regular.filter(\.isWatched).max(by: Episode.airOrder) else { return nil }
        let later = if show.isMovie {
            // Only a further part: another copy of the movie isn't next.
            regular.filter { ($0.number ?? 1) > (furthest.number ?? 1) }
        } else {
            regular.filter { !$0.isWatched && Episode.airOrder(furthest, $0) }
        }
        guard let next = later.min(by: Episode.airOrder) else { return nil }
        return next.isInProgress ? nil : next
    }

    /// The episode after this one, for autoplay and Playback → Next Episode:
    /// the next in season and episode order, staying among the specials if
    /// this is a special and out of them if it isn't. Nil at the end.
    static func episode(after episode: Episode) -> Episode? {
        neighbour(of: episode, step: 1)
    }

    /// The episode before this one, for Playback → Previous Episode, by the
    /// same rules as `episode(after:)`. Nil at the start.
    static func episode(before episode: Episode) -> Episode? {
        neighbour(of: episode, step: -1)
    }

    private static func neighbour(of episode: Episode, step: Int) -> Episode? {
        guard let show = episode.show else { return nil }
        let isSpecial = episode.season == 0
        let sameKind = show.presentEpisodes.filter { ($0.season == 0) == isSpecial }
        guard let index = sameKind.firstIndex(where: { $0.persistentModelID == episode.persistentModelID }) else {
            return nil
        }
        if show.isMovie && !isSpecial {
            let here = episode.number ?? 1
            return step > 0 ? sameKind.first { ($0.number ?? 1) > here } : sameKind.last { ($0.number ?? 1) < here }
        }
        let target = index + step
        return sameKind.indices.contains(target) ? sameKind[target] : nil
    }

    /// What the Play button on a show's page plays: the episode you're
    /// partway through (the most recent one), else the next one up, else the
    /// first unwatched episode, else the first episode.
    static func playTarget(in show: Show) -> Episode? {
        let present = show.presentEpisodes
        let partway = present.filter(\.isInProgress)
        if let resume = partway.max(by: { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }) {
            return resume
        }
        if let next = nextEpisode(in: show) { return next }
        let regular = present.filter { ($0.season ?? 0) > 0 }
        if show.isMovie { return regular.first ?? present.first }
        return regular.first(where: { !$0.isWatched }) ?? regular.first ?? present.first
    }
}

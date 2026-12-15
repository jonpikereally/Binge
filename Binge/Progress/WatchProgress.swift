//
//  WatchProgress.swift
//  Binge
//
//  Saves where you are in each episode and which ones you've watched.
//
//  • Listens to the player's snapshots (every 5 seconds while playing, and on
//    pause, end, close and quit), finds the episode for the file and applies
//    ProgressRules: save the position, or mark it watched.
//  • Starts episodes from where you left off (or from the beginning).
//  • Mark as Watched / Unwatched, for one episode or a whole season.
//  • Remembers your audio and subtitle choice per show, and hands it to the
//    player when another episode of the show starts.
//
//  The player only knows file URLs, so a file is matched to its episode by
//  path. That's still "by file identity": when a file is renamed or moved,
//  the next scan recognises it by its fingerprint and moves the same episode
//  record (progress and all) to the new path.
//

import Foundation
import SwiftData

@MainActor
@Observable
final class WatchProgress {
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let errors: ErrorCenter
    /// Read on every use, so a change in Settings → Playback applies at once.
    @ObservationIgnored private let rules: () -> ProgressRules

    /// The episode for the file playing now, so it isn't looked up every 5 seconds.
    @ObservationIgnored private var current: (path: String, episode: Episode?)?
    /// True once a failed save has been reported, so BG-301 shows once rather
    /// than every 5 seconds. Cleared when a save works again.
    @ObservationIgnored private var saveFailureReported = false

    init(library: Library, errors: ErrorCenter, rules: @escaping () -> ProgressRules = { .current }) {
        self.library = library
        self.errors = errors
        self.rules = rules
    }

    /// Starts listening to the player.
    func attach(to player: PlayerController) {
        player.onPlayback = { [weak self] snapshot in self?.record(snapshot) }
        player.onTrackChoice = { [weak self] url, choice in self?.rememberTracks(choice, for: url) }
    }

    // MARK: - Playing

    /// Where an episode starts: where you left off, unless `fromStart`.
    func startPoint(for episode: Episode, fromStart: Bool = false) -> Int {
        guard !fromStart else { return 0 }
        return rules().resumePoint(positionMs: episode.positionMs, durationMs: episode.durationMs)
    }

    /// Plays a library episode, resuming where you left off unless `fromStart`.
    /// The episode that's already playing in the corner just goes back to full size.
    func play(_ episode: Episode, with player: PlayerController, fromStart: Bool = false) {
        if player.isMinimized, !fromStart, player.status != .ended, isPlaying(episode, in: player) {
            player.isMinimized = false
            return
        }
        library.play(episode, with: player, startAtMs: startPoint(for: episode, fromStart: fromStart),
                     tracks: trackPreference(for: episode))
    }

    /// Plays a file opened from Finder, a drop or File → Open Video…. If it's
    /// an episode in the library it resumes and shows the episode's name.
    func open(_ url: URL, with player: PlayerController) {
        if let episode = episode(at: url) {
            player.open(url, title: episode.playerTitle, startAtMs: startPoint(for: episode),
                        tracks: trackPreference(for: episode))
        } else {
            player.open(url)
        }
    }

    // MARK: - Saving

    /// Saves a snapshot from the player. Files outside the library, and files
    /// closed before they started playing, are ignored.
    func record(_ snapshot: PlaybackSnapshot) {
        defer { if snapshot.reason == .closed { current = nil } }
        guard snapshot.didStart, let episode = cachedEpisode(for: snapshot.url) else { return }

        if snapshot.durationMs > 0 { episode.durationMs = snapshot.durationMs }
        let result = rules().record(positionMs: snapshot.positionMs, durationMs: episode.durationMs,
                                    reachedEnd: snapshot.reachedEnd)
        episode.positionMs = result.resumeMs
        if result.finished && !episode.isWatched {
            episode.isWatched = true
            episode.watchedAt = .now
        }
        episode.lastPlayedAt = .now
        save([episode])
    }

    // MARK: - Marking

    /// Mark as Watched / Unwatched. Either way the saved position is cleared,
    /// so the episode starts from the beginning next time.
    func setWatched(_ watched: Bool, for episodes: [Episode]) {
        for episode in episodes {
            if watched {
                if !episode.isWatched { episode.watchedAt = .now }
                episode.isWatched = true
            } else {
                episode.isWatched = false
                episode.watchedAt = nil
            }
            episode.positionMs = 0
        }
        save(episodes)
    }

    /// Remove from Continue Watching: forgets your place in this episode, so it
    /// starts from the beginning next time. Whether it's watched doesn't change.
    func removeFromContinueWatching(_ episode: Episode) {
        episode.positionMs = 0
        save([episode])
    }

    // MARK: - Tracks

    /// The show's remembered audio and subtitle choice, if any.
    func trackPreference(for episode: Episode) -> TrackPreference? {
        guard let show = episode.show else { return nil }
        let preference = TrackPreference(audio: show.preferredAudioTrack, subtitle: show.preferredSubtitleTrack)
        return preference.isEmpty ? nil : preference
    }

    /// Saves a track you picked as the show's choice for its other episodes.
    func rememberTracks(_ choice: TrackPreference, for url: URL) {
        guard let show = cachedEpisode(for: url)?.show else { return }
        if let audio = choice.audio { show.preferredAudioTrack = audio }
        if let subtitle = choice.subtitle { show.preferredSubtitleTrack = subtitle }
        save()
    }

    /// The library episode for the file that's playing, if it's one.
    func episode(playing url: URL?) -> Episode? {
        guard let url else { return nil }
        return cachedEpisode(for: url)
    }

    /// True if this episode is the one in the player, full size or in the corner.
    func isPlaying(_ episode: Episode, in player: PlayerController) -> Bool {
        self.episode(playing: player.currentURL)?.persistentModelID == episode.persistentModelID
    }

    // MARK: - Helpers

    private func cachedEpisode(for url: URL) -> Episode? {
        let path = url.path(percentEncoded: false)
        if let current, current.path == path { return current.episode }
        let found = episode(at: url)
        current = (path, found)
        return found
    }

    /// The library episode for a file, trying the path as given and in the
    /// form the library stores (/tmp versus /private/tmp, for instance).
    private func episode(at url: URL) -> Episode? {
        let paths = [url.path(percentEncoded: false), LibraryPath.normalized(url)]
        for path in Set(paths) {
            var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.path == path })
            descriptor.fetchLimit = 1
            do {
                if let found = try library.context.fetch(descriptor).first { return found }
            } catch {
                errors.report(.unexpected, detail: "Looking up the episode for \(path) failed: \(error)")
                return nil
            }
        }
        return nil
    }

    /// Saves, and has the cards of the changed episodes' shows drawn again.
    private func save(_ changed: [Episode] = []) {
        let context = library.context
        guard context.hasChanges else { return }
        if !changed.isEmpty {
            library.cardsChanged(for: changed.compactMap(\.show))
        }
        do {
            try context.save()
            saveFailureReported = false
        } catch {
            guard !saveFailureReported else { return }
            saveFailureReported = true
            errors.report(.progressSaveFailed, detail: "\(error)")
        }
    }
}

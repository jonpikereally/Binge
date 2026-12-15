//
//  NowPlaying.swift
//  Binge
//
//  Connects the player to the system's Now Playing controls, so the
//  keyboard's play/pause key, AirPods and headphone buttons, Control Center
//  and the Lock Screen (iPad) play and pause Binge.
//
//  The system sends those buttons to whichever app last said it was playing.
//  While a file is loaded Binge says so (title, position, length, playing or
//  paused); when nothing is loaded it clears that, so the keys go back to
//  Music or whatever else was playing.
//
//  The player knows nothing about this: NowPlaying watches its observable
//  state and calls its ordinary transport methods.
//

import Foundation
import MediaPlayer
import Observation

/// What the system's Now Playing panel shows, worked out from the player.
struct NowPlayingInfo: Equatable {
    var title: String
    var elapsedSeconds: Double
    /// 0 while the length isn't known.
    var durationSeconds: Double
    /// Playing or about to play: what the play/pause key should pause.
    var isPlaying: Bool
    /// The clock is actually moving (the system advances the shown position by itself).
    var clockRunning: Bool
}

/// A button the system passes on.
enum NowPlayingCommand: Equatable, Sendable {
    case play, pause, togglePlayPause
    case skipForward, skipBackward
    case seek(toSeconds: Double)
}

@MainActor
final class NowPlaying {

    /// Seconds jumped by the skip buttons; the same as the arrow keys.
    static let skipSeconds = 10

    private let player: PlayerController
    private var lastPublished: NowPlayingInfo?
    private var lastPublishedAt = ContinuousClock.now
    private var registered: [(MPRemoteCommand, Any)] = []

    init(player: PlayerController) {
        self.player = player
    }

    // MARK: - Starting and stopping

    /// Starts answering the system's buttons and keeping its panel up to date.
    func start() {
        guard registered.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        register(center.playCommand, .play)
        register(center.pauseCommand, .pause)
        register(center.togglePlayPauseCommand, .togglePlayPause)
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: Self.skipSeconds)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: Self.skipSeconds)]
        register(center.skipForwardCommand, .skipForward)
        register(center.skipBackwardCommand, .skipBackward)
        registerSeek(center.changePlaybackPositionCommand)
        // Binge has no previous/next track: keep those buttons greyed out.
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        refresh()
        observe()
    }

    /// Stops answering the system's buttons and clears its panel.
    func stop() {
        for (command, token) in registered { command.removeTarget(token) }
        registered = []
        publish(nil)
    }

    // MARK: - Buttons

    /// Does what a system button asks. Returns false when nothing is loaded
    /// (or the file failed), so the system can pass the button on.
    @discardableResult
    func handle(_ command: NowPlayingCommand) -> Bool {
        guard player.hasMedia, player.status != .failed else { return false }
        switch command {
        case .play: player.play()
        case .pause: player.pause()
        case .togglePlayPause: player.togglePlayPause()
        case .skipForward: player.skip(seconds: Self.skipSeconds)
        case .skipBackward: player.skip(seconds: -Self.skipSeconds)
        case .seek(let seconds): player.seek(toMs: Int(seconds * 1000))
        }
        refresh()
        return true
    }

    private func register(_ command: MPRemoteCommand, _ action: NowPlayingCommand) {
        command.isEnabled = true
        let token = command.addTarget(handler: Self.handler(owner: self) { _ in action })
        registered.append((command, token))
    }

    private func registerSeek(_ command: MPChangePlaybackPositionCommand) {
        command.isEnabled = true
        let token = command.addTarget(handler: Self.handler(owner: self) { event in
            (event as? MPChangePlaybackPositionCommandEvent).map { .seek(toSeconds: $0.positionTime) }
        })
        registered.append((command, token))
    }

    /// The system calls handlers on the main thread. These closures are made
    /// outside the main actor so Swift adds no isolation check that could
    /// crash if one ever arrived elsewhere; off the main thread the button
    /// is handed to the main actor instead.
    nonisolated private static func handler(
        owner: NowPlaying,
        _ command: @escaping @Sendable (MPRemoteCommandEvent) -> NowPlayingCommand?
    ) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { [weak owner] event in
            guard let owner else { return .noActionableNowPlayingItem }
            guard let action = command(event) else { return .commandFailed }
            guard Thread.isMainThread else {
                Task { @MainActor in owner.handle(action) }
                return .success
            }
            let handled = MainActor.assumeIsolated { owner.handle(action) }
            return handled ? .success : .noActionableNowPlayingItem
        }
    }

    // MARK: - The panel

    /// What the panel should show for the player right now; nil when nothing is loaded.
    static func info(for player: PlayerController) -> NowPlayingInfo? {
        guard player.hasMedia, player.status != .failed else { return nil }
        return NowPlayingInfo(
            title: player.title,
            elapsedSeconds: Double(player.timeMs) / 1000,
            durationSeconds: Double(player.lengthMs) / 1000,
            isPlaying: player.isPlayingOrStarting,
            clockRunning: player.status == .playing
        )
    }

    /// Whether the panel needs telling. While playing the system moves the
    /// position along by itself, so the player's clock ticking isn't news;
    /// a jump of more than 2 seconds (a seek) is.
    static func needsPublish(old: NowPlayingInfo?, new: NowPlayingInfo?, secondsSince: Double) -> Bool {
        guard let old, let new else { return old != new }
        if old.title != new.title || old.durationSeconds != new.durationSeconds
            || old.isPlaying != new.isPlaying || old.clockRunning != new.clockRunning {
            return true
        }
        let expected = old.elapsedSeconds + (old.clockRunning ? secondsSince : 0)
        return abs(new.elapsedSeconds - expected) > 2
    }

    /// Re-runs whenever anything `info(for:)` reads changes.
    private func observe() {
        guard !registered.isEmpty else { return }
        withObservationTracking {
            _ = Self.info(for: player)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
                self?.observe()
            }
        }
    }

    private func refresh() {
        guard !registered.isEmpty else { return }
        let info = Self.info(for: player)
        let since = ContinuousClock.now - lastPublishedAt
        let seconds = Double(since.components.seconds) + Double(since.components.attoseconds) / 1e18
        if Self.needsPublish(old: lastPublished, new: info, secondsSince: seconds) { publish(info) }
    }

    private func publish(_ info: NowPlayingInfo?) {
        lastPublished = info
        lastPublishedAt = .now
        let center = MPNowPlayingInfoCenter.default()
        guard let info else {
            center.nowPlayingInfo = nil
            #if os(macOS)
            center.playbackState = .stopped
            #endif
            return
        }
        var dict: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.elapsedSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: info.clockRunning ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if info.durationSeconds > 0 {
            dict[MPMediaItemPropertyPlaybackDuration] = info.durationSeconds
        }
        center.nowPlayingInfo = dict
        #if os(macOS)
        center.playbackState = info.isPlaying ? .playing : .paused
        #endif
    }
}

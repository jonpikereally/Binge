//
//  PlayerController.swift
//  Binge
//
//  Owns VLC's media player and turns its callbacks into simple observable
//  state (status, current time, length) for the SwiftUI views.
//
//  Threading: every VLC call is made on the main actor. VLC's delegate
//  callbacks may arrive on VLC's own threads, so they hop to the main actor
//  and then read VLC's *live* state, which makes late or out-of-order
//  callbacks harmless.
//
//  Watch progress: the player knows nothing about the library. It hands a
//  PlaybackSnapshot to `onPlayback` every 5 seconds while playing, and when
//  you pause, when the file ends and when it's closed (going back to the
//  library, closing the window, opening another file or quitting).
//  WatchProgress listens and saves.
//
//  Tracks: once a file plays, `audioTracks` and `subtitleTracks` list what
//  it has. A TrackPreference passed to open() (the show's last choice) is
//  applied as playback starts, and when you pick a track `onTrackChoice`
//  reports it so it can be remembered for the show (see MediaTracks.swift).
//

#if os(macOS)
import AppKit
import VLCKit
#else
import MobileVLCKit
import UIKit
#endif
import Observation

/// Where playback is, handed to whoever saves watch progress.
struct PlaybackSnapshot: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case periodic   // every few seconds while playing
        case paused
        case ended      // ran to the end of the file
        case closed     // stopped: back to the library, window closed, another file, quit
    }

    let url: URL
    let reason: Reason
    let positionMs: Int
    /// 0 when VLC hasn't worked out the length.
    let durationMs: Int
    /// False until the file has really played. A file closed while it was
    /// still opening says nothing about where you are, so it isn't saved.
    let didStart: Bool
    /// Playback ran to the end of the file.
    let reachedEnd: Bool
}

@MainActor
@Observable
final class PlayerController: NSObject {

    /// What the player is doing, simplified from VLC's states.
    enum Status: Equatable {
        case idle      // nothing loaded
        case opening   // VLC is opening the file and hasn't shown a frame yet
        case playing
        case paused
        case ended     // reached the end of the file
        case failed    // VLC reported an error (already shown to the user)
    }

    // MARK: - Observable state

    private(set) var status: Status = .idle
    private(set) var currentURL: URL?
    /// Current playback position in milliseconds.
    private(set) var timeMs = 0
    /// Length of the file in milliseconds (0 until VLC knows it).
    private(set) var lengthMs = 0
    /// Volume 0–100 (VLC's 100 is normal level). Remembered between launches.
    private(set) var volume: Int
    private(set) var isMuted = false

    /// The file's audio and subtitle tracks (empty until it starts playing).
    private(set) var audioTracks: [MediaTrack] = []
    private(set) var subtitleTracks: [MediaTrack] = []
    /// The selected tracks' ids. -1 means none (subtitles off).
    private(set) var currentAudioTrackID: Int32 = -1
    private(set) var currentSubtitleID: Int32 = -1

    /// Where this file was resumed from, while the "Start Over" offer is up.
    /// Cleared once playback moves 10 seconds away from it (or you seek).
    private(set) var resumedFromMs: Int?

    var hasMedia: Bool { currentURL != nil }

    /// True while the video is in the corner of the library (MiniPlayerView).
    /// Opening a file always starts full size.
    var isMinimized = false

    /// Back to the library: what's playing carries on in the corner. Paused
    /// or finished, there's nothing to carry on, so it closes.
    func leaveForLibrary() {
        if isPlayingOrStarting { isMinimized = true } else { close() }
    }

    /// What the window and controls show: the episode's name when it came
    /// from the library, otherwise the file name without its extension.
    var title: String {
        displayTitle ?? currentURL?.deletingPathExtension().lastPathComponent ?? ""
    }
    private var displayTitle: String?

    /// True while playing or about to play; drives the play/pause button.
    var isPlayingOrStarting: Bool { status == .playing || status == .opening }

    /// How far through the file we are, 0…1.
    var fraction: Double {
        lengthMs > 0 ? min(1, Double(timeMs) / Double(lengthMs)) : 0
    }

    // MARK: - VLC objects (not observed)

    /// The view VLC draws into. Created once and reused for every file.
    @ObservationIgnored let videoView: PlatformVideoView
    @ObservationIgnored private let mediaPlayer: VLCMediaPlayer
    @ObservationIgnored private let errors: ErrorCenter

    /// A seek to do as soon as playback actually starts. VLC ignores seeks
    /// while a file is still opening, so they're parked here until then.
    @ObservationIgnored private var pendingSeekMs: Int?
    /// A seek VLC may not have caught up with yet. Until it reports a time
    /// near the target (or a second passes), its time updates still carry
    /// the old position and would undo a quick second skip.
    @ObservationIgnored private var seekInFlight: (targetMs: Int, since: ContinuousClock.Instant)?

    /// Whether the current file has shown at least one frame (its clock has
    /// moved). Separates "couldn't open" (BG-103) from "stopped partway" (BG-104).
    @ObservationIgnored private var hasStartedPlaying = false

    /// True between Binge asking VLC to pause and the user resuming. VLC also
    /// reports "paused" when a file runs out, so this tells the two apart.
    @ObservationIgnored private var pauseRequested = false

    /// Called with a snapshot at every point watch progress should be saved.
    @ObservationIgnored var onPlayback: ((PlaybackSnapshot) -> Void)?
    /// How often a snapshot is sent while playing. Tests shorten it.
    @ObservationIgnored var progressInterval: Duration = .seconds(5)
    @ObservationIgnored private var lastSnapshotAt = ContinuousClock.now

    /// Called when you pick an audio or subtitle track, with the file and the
    /// choice (only the part you changed is set).
    @ObservationIgnored var onTrackChoice: ((URL, TrackPreference) -> Void)?
    /// The show's remembered tracks still to pick in this file. VLC can list
    /// a file's tracks a little after playback starts, so each part waits
    /// until a matching track turns up (or you pick one yourself).
    @ObservationIgnored private var pendingTracks = TrackPreference()

    private static let volumeKey = "player.volume"

    init(errors: ErrorCenter) {
        self.errors = errors
        #if os(macOS)
        let view = VLCVideoView(frame: .zero)
        view.backColor = .black
        self.videoView = view
        self.mediaPlayer = VLCMediaPlayer(videoView: view)
        #else
        let view = UIView(frame: .zero)
        view.backgroundColor = .black
        self.videoView = view
        let player = VLCMediaPlayer()
        player.drawable = view
        self.mediaPlayer = player
        #endif
        let savedVolume = UserDefaults.standard.object(forKey: Self.volumeKey) as? Int
        self.volume = min(100, max(0, savedVolume ?? 100))
        super.init()
        mediaPlayer.delegate = self

        // Stop VLC cleanly on quit so it lets go of the file, and so the
        // last position gets saved (close() sends a snapshot).
        #if os(macOS)
        let quitting = NSApplication.willTerminateNotification
        #else
        let quitting = UIApplication.willTerminateNotification
        #endif
        NotificationCenter.default.addObserver(
            forName: quitting, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    // MARK: - Opening and closing

    /// Opens a video file and starts playing it, from `startAtMs` when that's
    /// more than 0 (resuming an episode). `title` replaces the file name in
    /// the window and controls, e.g. "The Office · S2E3 · Diversity Day" for
    /// a library episode. Problems are reported to the ErrorCenter rather than thrown.
    func open(_ url: URL, title: String? = nil, startAtMs: Int = 0, tracks: TrackPreference? = nil) {
        if let problem = Self.problem(with: url) {
            errors.report(problem)
            return
        }
        // Save where the file that's playing now got to before replacing it.
        if hasMedia { sendSnapshot(.closed) }
        mediaPlayer.stop()
        isMinimized = false
        currentURL = url
        displayTitle = title
        lengthMs = 0
        hasStartedPlaying = false
        pauseRequested = false
        status = .opening
        lastSnapshotAt = .now
        resetTracks()
        pendingTracks = tracks ?? TrackPreference()
        seekInFlight = nil

        let media = VLCMedia(url: url)
        let start = max(0, startAtMs)
        timeMs = start
        resumedFromMs = start > 0 ? start : nil
        if start > 0 {
            // Ask VLC to open the file at that point, so it doesn't flash the
            // first frames. The parked seek is the fallback in case VLC
            // ignores the option for some format (see vlcTimeChanged).
            media.addOption(":start-time=\(Double(start) / 1000)")
            pendingSeekMs = start
        } else {
            pendingSeekMs = nil
        }
        mediaPlayer.media = media
        mediaPlayer.play()
    }

    /// Stops playback and unloads the file.
    func close() {
        guard hasMedia else { return }
        sendSnapshot(.closed)
        resumedFromMs = nil
        mediaPlayer.stop()
        mediaPlayer.media = nil
        isMinimized = false
        currentURL = nil
        displayTitle = nil
        resetTracks()
        status = .idle
        timeMs = 0
        lengthMs = 0
        pendingSeekMs = nil
    }

    /// Checks a URL before handing it to VLC, so a missing or unreadable file
    /// gets its own error code instead of VLC's generic failure.
    /// Returns nil when the file looks playable.
    nonisolated static func problem(with url: URL) -> BingeError? {
        guard url.isFileURL else {
            return BingeError(.notAFile, detail: url.absoluteString)
        }
        let path = url.path(percentEncoded: false)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return BingeError(.fileNotFound, detail: path)
        }
        if isDirectory.boolValue {
            return BingeError(.notAFile, detail: path)
        }
        guard FileManager.default.isReadableFile(atPath: path) else {
            return BingeError(.fileNotReadable, detail: path)
        }
        return nil
    }

    // MARK: - Transport

    func togglePlayPause() {
        guard hasMedia, status != .failed else { return }
        if status != .ended && mediaPlayer.isPlaying {
            pause()
        } else {
            play()
        }
    }

    /// Plays (or carries on playing); after the end, plays the file again.
    func play() {
        guard hasMedia, status != .failed else { return }
        if status == .ended {
            restart(atMs: 0)
        } else if !mediaPlayer.isPlaying {
            pauseRequested = false
            mediaPlayer.play()
        }
    }

    /// Pauses, if it's playing.
    func pause() {
        guard hasMedia, status != .failed, status != .ended, mediaPlayer.isPlaying else { return }
        pauseRequested = true
        mediaPlayer.pause()
        sendSnapshot(.paused)
    }

    /// Jumps forwards (positive) or backwards (negative) by a number of seconds.
    func skip(seconds: Int) {
        guard hasMedia, status != .failed else { return }
        if lengthMs == 0 && status != .ended {
            // Length not known yet: let VLC do a relative jump.
            if seconds >= 0 {
                mediaPlayer.jumpForward(Int32(seconds))
            } else {
                mediaPlayer.jumpBackward(Int32(-seconds))
            }
            return
        }
        seek(toMs: timeMs + seconds * 1000)
    }

    /// Seeks to a point given as a fraction of the file, 0…1 (the scrub bar).
    func seek(toFraction fraction: Double) {
        guard lengthMs > 0 else { return }
        seek(toMs: Int(fraction * Double(lengthMs)))
    }

    /// Seeks to an absolute time in milliseconds.
    func seek(toMs requestedMs: Int) {
        guard hasMedia, status != .failed else { return }
        // Stay a second short of the end so a seek never silently finishes the file.
        let upperBound = lengthMs > 0 ? max(0, lengthMs - 1000) : Int(Int32.max)
        let target = min(max(0, requestedMs), upperBound)

        switch status {
        case .ended:
            restart(atMs: target)
        case .opening:
            pendingSeekMs = target
            timeMs = target
        default:
            mediaPlayer.time = VLCTime(int: Int32(clamping: target))
            timeMs = target   // VLC doesn't always send a time update while paused
            seekInFlight = (target, .now)
        }
        expireResumeOffer()
    }

    /// The "Start Over" button shown after resuming: back to the beginning.
    func startOver() {
        resumedFromMs = nil
        seek(toMs: 0)
    }

    /// Plays the current file again after it has ended, optionally from a point.
    private func restart(atMs ms: Int) {
        pendingSeekMs = ms > 0 ? ms : nil
        seekInFlight = nil
        pauseRequested = false
        timeMs = ms
        status = .opening
        mediaPlayer.stop()
        mediaPlayer.play()
    }

    // MARK: - Audio

    func setVolume(_ newValue: Int) {
        volume = min(100, max(0, newValue))
        UserDefaults.standard.set(volume, forKey: Self.volumeKey)
        if isMuted && volume > 0 { isMuted = false }
        applyAudioSettings()
    }

    func toggleMute() {
        isMuted.toggle()
        applyAudioSettings()
    }

    /// VLC only has an audio output once a file is playing, so this is also
    /// called every time playback starts.
    private func applyAudioSettings() {
        guard let audio = mediaPlayer.audio else { return }
        audio.volume = Int32(volume)
        audio.isMuted = isMuted
    }

    // MARK: - Tracks

    func selectAudioTrack(_ track: MediaTrack) {
        guard hasMedia else { return }
        pendingTracks.audio = nil   // your pick beats the remembered one
        mediaPlayer.currentAudioTrackIndex = track.id
        refreshTracks()
        if let url = currentURL { onTrackChoice?(url, TrackPreference(audio: track.name)) }
    }

    /// Picks a subtitle track, or turns subtitles off with nil.
    func selectSubtitle(_ track: MediaTrack?) {
        guard hasMedia else { return }
        pendingTracks.subtitle = nil
        mediaPlayer.currentVideoSubTitleIndex = track?.id ?? -1
        refreshTracks()
        if let url = currentURL {
            onTrackChoice?(url, TrackPreference(subtitle: track?.name ?? TrackPreference.subtitlesOff))
        }
    }

    /// Reads the file's tracks from VLC. VLC lists a "Disable" entry with
    /// id -1 in each list; Binge offers its own "Off" instead.
    private func refreshTracks() {
        let audio = Self.tracks(ids: mediaPlayer.audioTrackIndexes, names: mediaPlayer.audioTrackNames)
        let subtitles = Self.tracks(ids: mediaPlayer.videoSubTitlesIndexes, names: mediaPlayer.videoSubTitlesNames)
        if audio != audioTracks { audioTracks = audio }
        if subtitles != subtitleTracks { subtitleTracks = subtitles }
        let audioID = mediaPlayer.currentAudioTrackIndex
        let subtitleID = mediaPlayer.currentVideoSubTitleIndex
        if audioID != currentAudioTrackID { currentAudioTrackID = audioID }
        if subtitleID != currentSubtitleID { currentSubtitleID = subtitleID }
    }

    private static func tracks(ids: [Any]?, names: [Any]?) -> [MediaTrack] {
        let ids = (ids ?? []).compactMap { ($0 as? NSNumber)?.int32Value }
        let names = (names ?? []).map { ($0 as? String) ?? "" }
        return zip(ids, names).filter { $0.0 >= 0 }.map { MediaTrack(id: $0.0, name: $0.1) }
    }

    /// Re-reads the tracks and picks any remembered ones that have turned
    /// up. Runs when playback starts and whenever VLC adds a track.
    private func applyPendingTracks() {
        refreshTracks()
        guard !pendingTracks.isEmpty else { return }

        if let name = pendingTracks.audio, let track = TrackMatcher.match(name, in: audioTracks) {
            mediaPlayer.currentAudioTrackIndex = track.id
            pendingTracks.audio = nil
        }
        if let name = pendingTracks.subtitle {
            if name == TrackPreference.subtitlesOff {
                // Keep waiting until a subtitle track shows up, in case VLC
                // turns on a default one as it does.
                if !subtitleTracks.isEmpty {
                    mediaPlayer.currentVideoSubTitleIndex = -1
                    pendingTracks.subtitle = nil
                }
            } else if let track = TrackMatcher.match(name, in: subtitleTracks) {
                mediaPlayer.currentVideoSubTitleIndex = track.id
                pendingTracks.subtitle = nil
            }
        }
        refreshTracks()
    }

    private func resetTracks() {
        audioTracks = []
        subtitleTracks = []
        currentAudioTrackID = -1
        currentSubtitleID = -1
        pendingTracks = TrackPreference()
    }

    // MARK: - Reacting to VLC
    //
    // What VLCKit 3.7.4 actually reports (traced on 2026-12-06, see
    // PlayerPlaybackTests), which is not what the state names suggest:
    //  • While a file plays it sends "buffering" over and over with
    //    isPlaying = true, and often never sends "playing" at all.
    //  • When a file runs out it sends "paused", not "ended".
    //  • A file it can't decode (random bytes) sends "playing" then "paused"
    //    at 0:00, with no "error".
    // So Binge decides for itself:
    //  • playing = VLC says isPlaying and the clock has moved;
    //  • paused  = "paused" after Binge asked for a pause;
    //  • ended   = "paused"/"ended" that Binge didn't ask for, near the end;
    //  • BG-103  = it stopped like that without ever showing a frame.

    fileprivate func vlcStateChanged() {
        guard hasMedia, status != .failed else { return }
        refreshLength()

        switch mediaPlayer.state {
        case .error:
            fail(hasStartedPlaying ? .playbackStopped : .cannotOpen,
                 vlcMessage: VLCLibrary.currentErrorMessage ?? "VLC gave no further detail.")

        case .ended:
            playbackRanOut()

        case .paused:
            if pauseRequested {
                status = .paused
            } else if !hasStartedPlaying || isNearEnd {
                playbackRanOut()
            } else {
                // VLC paused by itself in the middle; just show it as paused.
                status = .paused
                sendSnapshot(.paused)
            }

        case .opening, .buffering, .playing, .esAdded:
            if hasStartedPlaying && mediaPlayer.state == .esAdded { applyPendingTracks() }
            if mediaPlayer.isPlaying && hasStartedPlaying {
                // Resumed after a pause.
                markPlaying()
            } else if !hasStartedPlaying && !pauseRequested {
                status = .opening
            }

        case .stopped:
            // Only happens when Binge itself stops VLC, and Binge sets its own
            // status when it does that.
            break

        @unknown default:
            break
        }
    }

    fileprivate func vlcTimeChanged() {
        guard hasMedia, status != .failed else { return }
        refreshLength()

        if let target = pendingSeekMs, mediaPlayer.isPlaying {
            // Playback is running now, so VLC will accept the parked seek.
            // When resuming, VLC has usually opened the file at the right
            // place already (the start-time option); seeking again would
            // only make it stutter.
            pendingSeekMs = nil
            let vlcMs = Int(mediaPlayer.time.intValue)
            if abs(vlcMs - target) > 1_500 {
                mediaPlayer.time = VLCTime(int: Int32(clamping: target))
                timeMs = target
            } else {
                timeMs = vlcMs
            }
            markPlaying()
            return
        }
        // While a seek is still parked, ignore VLC's time so the bar doesn't jump back.
        guard pendingSeekMs == nil else { return }
        if let seek = seekInFlight {
            let vlcMs = Int(mediaPlayer.time.intValue)
            guard abs(vlcMs - seek.targetMs) < 1_500 || ContinuousClock.now - seek.since > .seconds(1) else {
                return   // still the old position
            }
            seekInFlight = nil
        }

        timeMs = Int(mediaPlayer.time.intValue)
        if timeMs > 0 && mediaPlayer.isPlaying { markPlaying() }
        expireResumeOffer()

        if status == .playing && ContinuousClock.now - lastSnapshotAt >= progressInterval {
            sendSnapshot(.periodic)
        }
    }

    /// The "Start Over" offer goes once playback is 10 seconds from where it resumed.
    private func expireResumeOffer() {
        if let from = resumedFromMs, abs(timeMs - from) >= 10_000 {
            resumedFromMs = nil
        }
    }

    /// Hands where playback is to `onPlayback` (WatchProgress saves it).
    private func sendSnapshot(_ reason: PlaybackSnapshot.Reason) {
        lastSnapshotAt = .now
        guard let url = currentURL, let onPlayback else { return }
        onPlayback(PlaybackSnapshot(url: url, reason: reason, positionMs: timeMs, durationMs: lengthMs,
                                    didStart: hasStartedPlaying, reachedEnd: status == .ended))
    }

    /// Playback is really running (the clock moves).
    private func markPlaying() {
        hasStartedPlaying = true
        pauseRequested = false
        if status != .playing {
            status = .playing
            applyAudioSettings()
            applyPendingTracks()   // later tracks come with VLC's esAdded
        }
    }

    /// VLC stopped on its own: the end of the file, or a file it couldn't play.
    private func playbackRanOut() {
        guard hasStartedPlaying else {
            fail(.cannotOpen, vlcMessage: VLCLibrary.currentErrorMessage
                 ?? "VLC opened the file but found nothing it could play.")
            return
        }
        status = .ended
        if lengthMs > 0 { timeMs = lengthMs }
        resumedFromMs = nil
        sendSnapshot(.ended)
    }

    /// Within the last 3 seconds (or 2 %) of the file, judged by VLC's own clock.
    private var isNearEnd: Bool {
        guard lengthMs > 0 else { return true }
        let remaining = lengthMs - Int(mediaPlayer.time.intValue)
        return remaining <= max(3_000, lengthMs / 50)
    }

    private func fail(_ code: ErrorCode, vlcMessage: String) {
        guard status != .failed, let url = currentURL else { return }
        status = .failed
        errors.report(BingeError(code, detail: "\(url.path(percentEncoded: false))\nVLC: \(vlcMessage)"))
    }

    private func refreshLength() {
        guard lengthMs == 0, let media = mediaPlayer.media else { return }
        let ms = Int(media.length.intValue)
        if ms > 0 { lengthMs = ms }
    }
}

// MARK: - VLC delegate

extension PlayerController: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in self?.vlcStateChanged() }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in self?.vlcTimeChanged() }
    }
}

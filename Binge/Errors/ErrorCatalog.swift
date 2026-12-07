//
//  ErrorCatalog.swift
//  Binge
//
//  THE single list of every error code Binge can show — the one source file the
//  Error List window, the error sheet, the tooltips and "Copy Error Details" all
//  read from, so the list can't drift out of sync with the code.
//
//  Rules:
//  • Codes are "BG-" plus three digits, grouped by area in hundreds (see ErrorArea).
//  • Never renumber or reuse a code. If one stops being used, leave it here.
//  • Adding a case won't compile until its title, meaning and fix are written
//    (the switches below are exhaustive) — that's what keeps the list complete.
//  • Setup scripts print BG-8xx codes; ErrorCatalogTests checks every code the
//    scripts mention is listed here.
//

import Foundation

/// The hundreds group a code belongs to (BG-1xx = playback, and so on).
enum ErrorArea: Int, CaseIterable, Identifiable, Sendable {
    case playback = 1
    case library = 2
    case progress = 3
    case home = 4
    case artwork = 5
    case settings = 6
    case setup = 8
    case general = 9

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .playback: "Playback (BG-1xx)"
        case .library: "Library and scanning (BG-2xx)"
        case .progress: "Watch progress and saved data (BG-3xx)"
        case .home: "Home screen (BG-4xx)"
        case .artwork: "Artwork and TMDB (BG-5xx)"
        case .settings: "Settings and Keychain (BG-6xx)"
        case .setup: "Setup scripts, shown in Terminal (BG-8xx)"
        case .general: "General (BG-9xx)"
        }
    }
}

/// Every error code Binge can show or print.
enum ErrorCode: String, CaseIterable, Identifiable, Sendable {

    // MARK: 1xx Playback
    case fileNotFound = "BG-101"
    case fileNotReadable = "BG-102"
    case cannotOpen = "BG-103"
    case playbackStopped = "BG-104"
    case notAFile = "BG-105"

    // MARK: 2xx Library
    case folderOffline = "BG-201"
    case folderNotReadable = "BG-202"
    case folderOverlaps = "BG-203"
    case scanFailed = "BG-204"
    case filesUnreadable = "BG-205"

    // MARK: 3xx Watch progress
    case progressSaveFailed = "BG-301"

    // MARK: 5xx Artwork and TMDB
    case tmdbKeyRejected = "BG-501"
    case tmdbUnreachable = "BG-502"
    case tmdbUnexpectedReply = "BG-503"
    case artworkSaveFailed = "BG-504"

    // MARK: 6xx Settings and Keychain
    case keychainSaveFailed = "BG-601"
    case keychainReadFailed = "BG-602"

    // MARK: 8xx Setup scripts (printed in Terminal, never shown in the app)
    case vlckitDownloadFailed = "BG-801"
    case vlckitChecksumMismatch = "BG-802"
    case vlckitUnpackFailed = "BG-803"

    // MARK: 9xx General
    case databaseOpenFailed = "BG-901"
    case databaseSaveFailed = "BG-902"
    case unexpected = "BG-999"

    var id: String { rawValue }

    /// The numeric part, e.g. 101.
    var number: Int { Int(rawValue.dropFirst(3)) ?? 999 }

    var area: ErrorArea { ErrorArea(rawValue: number / 100) ?? .general }

    /// Short headline shown in the error sheet.
    var title: String {
        switch self {
        case .fileNotFound: "Video file not found"
        case .fileNotReadable: "Binge isn't allowed to read this file"
        case .cannotOpen: "VLC couldn't open this file"
        case .playbackStopped: "Playback stopped unexpectedly"
        case .notAFile: "That isn't a video file"
        case .folderOffline: "Library folder not connected"
        case .folderNotReadable: "Binge isn't allowed to read this library folder"
        case .folderOverlaps: "That folder is already in your library"
        case .scanFailed: "Couldn't finish scanning a library folder"
        case .filesUnreadable: "Some files couldn't be read"
        case .progressSaveFailed: "Couldn't save your watch progress"
        case .tmdbKeyRejected: "TMDB didn't accept your API key"
        case .tmdbUnreachable: "Couldn't reach TMDB"
        case .tmdbUnexpectedReply: "TMDB sent a reply Binge didn't understand"
        case .artworkSaveFailed: "Couldn't save artwork"
        case .keychainSaveFailed: "Couldn't save your TMDB key in the Keychain"
        case .keychainReadFailed: "Couldn't read your TMDB key from the Keychain"
        case .vlckitDownloadFailed: "Couldn't download VLCKit"
        case .vlckitChecksumMismatch: "The VLCKit download didn't match"
        case .vlckitUnpackFailed: "Couldn't unpack VLCKit"
        case .databaseOpenFailed: "Couldn't open Binge's library"
        case .databaseSaveFailed: "Couldn't save library changes"
        case .unexpected: "Something unexpected went wrong"
        }
    }

    /// What happened, in plain English.
    var meaning: String {
        switch self {
        case .fileNotFound:
            "Binge couldn't find the file at the path shown. It was moved, renamed or deleted, or it's on a drive or NAS that isn't connected right now."
        case .fileNotReadable:
            "The file is there, but macOS or the NAS won't let Binge read it."
        case .cannotOpen:
            "The playback engine (VLC) failed before the video started. The file may be damaged, still downloading or copying, or in a format VLC can't decode."
        case .playbackStopped:
            "The video started, but VLC hit an error partway through. Usually the NAS or drive disconnected, or the file is damaged from that point on."
        case .notAFile:
            "You opened something that isn't a single video file, such as an app or a web link. Binge plays video files from your Mac or NAS. (Opening or dropping a folder adds it to your library instead.)"
        case .folderOffline:
            "The folder isn't there right now: usually the NAS is off or its shared folder isn't mounted, or an external drive is unplugged. Shows from it stay in your library, marked unavailable, and their progress is kept. If the folder is there but suddenly empty, Binge treats it the same way rather than forget everything in it."
        case .folderNotReadable:
            "The folder is there, but macOS or the NAS won't let Binge look inside it."
        case .folderOverlaps:
            "The folder you picked is already a library folder, or is inside one, or contains one. Its shows would be scanned twice."
        case .scanFailed:
            "Something went wrong partway through scanning the folder, so some shows in it may be missing or out of date. Details shows the system's message."
        case .filesUnreadable:
            "Binge found these video files but couldn't read their first and last few kilobytes, which it uses to recognise a file after it's renamed or moved. They still play if they're readable later, but progress may not follow them if they're renamed."
        case .progressSaveFailed:
            "Binge couldn't write where you are in an episode, or which episodes you've watched, to its library file. Playback carries on, and Binge keeps trying every few seconds while you watch, but if it quits before a save works you may resume from an earlier point. This message only shows once until a save works again."
        case .tmdbKeyRejected:
            "TMDB (The Movie Database, where Binge gets posters and episode stills) said the key in Settings → Artwork isn't valid. It may be mistyped, cut short when pasted, or revoked. Until it's fixed, Binge shows frames from your video files instead."
        case .tmdbUnreachable:
            "Binge couldn't connect to TMDB: the Mac is offline, TMDB is down, or a firewall, VPN or DNS filter is blocking api.themoviedb.org. Binge shows frames from your video files meanwhile and tries TMDB again a few minutes later."
        case .tmdbUnexpectedReply:
            "TMDB answered, but not with what Binge expected: usually \"too many requests\" (HTTP 429) or a temporary server error (HTTP 5xx). Binge shows frames from your video files meanwhile and tries TMDB again a few minutes later."
        case .artworkSaveFailed:
            "Binge got a poster, still or frame but couldn't save it in its artwork folder (~/Library/Caches/Binge/Artwork). The picture still shows, but Binge will have to fetch it again next time."
        case .keychainSaveFailed:
            "macOS wouldn't let Binge store the key in your login keychain, so it wasn't saved. Usually the keychain is locked, or the request was denied."
        case .keychainReadFailed:
            "Binge has a TMDB key in your Keychain but macOS didn't let it read the key, usually because Deny was clicked when macOS asked. (Because Binge isn't signed with a developer certificate, macOS asks again after each new build.) Binge shows frames from your video files until it can read the key."
        case .vlckitDownloadFailed:
            "scripts/fetch-vlckit.sh couldn't download the VLCKit playback engine from download.videolan.org."
        case .vlckitChecksumMismatch:
            "The downloaded VLCKit file's SHA-256 checksum isn't the one the script expects, so it may be corrupt or not VideoLAN's official file. The script threw it away."
        case .vlckitUnpackFailed:
            "The VLCKit download was fine, but unpacking it or copying VLCKit.xcframework into Packages/VLCKit failed."
        case .databaseOpenFailed:
            "The file where Binge keeps your library and watch progress (~/Library/Application Support/Binge/Library.store) couldn't be opened. Binge is running with a temporary library, so nothing you do now will be saved."
        case .databaseSaveFailed:
            "Binge couldn't write the latest library changes to disk. They'll be lost when Binge quits unless a later save works."
        case .unexpected:
            "Binge hit a situation its code didn't plan for. This is a bug, not something you did."
        }
    }

    /// What to try.
    var fix: String {
        switch self {
        case .fileNotFound:
            "Check the file is still there in Finder. If it's on your NAS or an external drive, reconnect it (Finder → Go → Connect to Server…) and try again."
        case .fileNotReadable:
            "In System Settings → Privacy & Security → Files and Folders, allow Binge to use the drive or network volume. For a NAS file, check that your Synology user can read that shared folder. Get Info on the file in Finder shows its permissions."
        case .cannotOpen:
            "Try the same file in the VLC app. If it fails there too, the file is the problem: download or copy it again. The VLC message under Details often names the cause."
        case .playbackStopped:
            "Check your network or the drive, then open the file again. If it always stops at the same point, the file is damaged there."
        case .notAFile:
            "Choose a single video file (MKV, MP4, AVI and so on)."
        case .folderOffline:
            "Turn the NAS on, or plug the drive in, then click Connect (or use Finder → Go → Connect to Server…). Binge rescans by itself when the volume appears. If you emptied or deleted the folder on purpose, remove it in Settings → Library."
        case .folderNotReadable:
            "In System Settings → Privacy & Security → Files and Folders, allow Binge to use the drive or network volumes. For a NAS folder, check that your Synology user can read that shared folder, then click Rescan."
        case .folderOverlaps:
            "Nothing to fix: the shows are already in your library. To use a different folder, remove the existing one in Settings → Library first."
        case .scanFailed:
            "Check the drive or network connection and click Rescan. If it keeps happening, click Copy Error Details and look at the message."
        case .filesUnreadable:
            "Check your Synology user can read every file in the shared folder (files copied in by another user sometimes can't be read), then click Rescan."
        case .progressSaveFailed:
            "Check your Mac's disk isn't full. If the message comes back after you free up space, quit and reopen Binge; if it still happens, Copy Error Details shows the system's message."
        case .tmdbKeyRejected:
            "On themoviedb.org, open Settings → API and copy either the API Key or the API Read Access Token (both work). Paste it into Binge → Settings → Artwork and click Save Key."
        case .tmdbUnreachable:
            "Check the Mac is online and that themoviedb.org opens in a browser. Nothing else to do: Binge tries again by itself, or click Refresh All Artwork in Settings → Artwork."
        case .tmdbUnexpectedReply:
            "Wait a few minutes; Binge tries again by itself. If it keeps happening, Copy Error Details shows TMDB's reply."
        case .artworkSaveFailed:
            "Check your Mac's disk isn't full, then click Refresh All Artwork in Settings → Artwork."
        case .keychainSaveFailed:
            "Open Keychain Access and make sure the login keychain is unlocked, then click Save Key again. Copy Error Details shows macOS's reason."
        case .keychainReadFailed:
            "Quit and reopen Binge, and when macOS asks whether Binge may use \"Binge TMDB key\", click Always Allow. Or paste the key into Settings → Artwork again and click Save Key."
        case .vlckitDownloadFailed:
            "Check your internet connection and run scripts/fetch-vlckit.sh again. If VideoLAN moved the file, the URL at the top of the script needs updating."
        case .vlckitChecksumMismatch:
            "Run the script again. If it keeps failing, VideoLAN may have replaced the file: check download.videolan.org/cocoapods/prod before changing the checksum in the script."
        case .vlckitUnpackFailed:
            "Make sure there's at least 1 GB free and the Binge folder isn't read-only, then run scripts/fetch-vlckit.sh again."
        case .databaseOpenFailed:
            "Quit and reopen Binge. If it happens again, check the disk isn't full. As a last resort, quit Binge and move the Binge folder in ~/Library/Application Support to the Desktop: Binge starts a fresh library, and the moved folder keeps the old data."
        case .databaseSaveFailed:
            "Check your Mac's disk isn't full, then rescan or try the change again."
        case .unexpected:
            "Click Copy Error Details and paste them into an AI assistant along with this Error List (Copy Whole List). Restarting Binge usually gets you going again."
        }
    }
}

/// Shared wording for tooltips and the copyable list.
enum ErrorHelp {
    /// Hover text on every piece of error text.
    static func tooltip(for code: ErrorCode) -> String {
        "Error \(code.rawValue). Check the Error List (Help → Binge Error List) for what this code means and how to fix it."
    }

    /// The whole catalogue as plain text, for pasting into an AI assistant.
    static var listAsText: String {
        var lines = ["# Binge error codes", ""]
        for area in ErrorArea.allCases {
            let codes = ErrorCode.allCases.filter { $0.area == area }
            guard !codes.isEmpty else { continue }
            lines.append("## \(area.name)")
            for code in codes {
                lines.append("- \(code.rawValue) — \(code.title). \(code.meaning) What to try: \(code.fix)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

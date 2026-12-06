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

    // MARK: 8xx Setup scripts (printed in Terminal, never shown in the app)
    case vlckitDownloadFailed = "BG-801"
    case vlckitChecksumMismatch = "BG-802"
    case vlckitUnpackFailed = "BG-803"

    // MARK: 9xx General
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
        case .vlckitDownloadFailed: "Couldn't download VLCKit"
        case .vlckitChecksumMismatch: "The VLCKit download didn't match"
        case .vlckitUnpackFailed: "Couldn't unpack VLCKit"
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
            "You opened a folder, an app or a web link. Binge plays video files from your Mac or NAS."
        case .vlckitDownloadFailed:
            "scripts/fetch-vlckit.sh couldn't download the VLCKit playback engine from download.videolan.org."
        case .vlckitChecksumMismatch:
            "The downloaded VLCKit file's SHA-256 checksum isn't the one the script expects, so it may be corrupt or not VideoLAN's official file. The script threw it away."
        case .vlckitUnpackFailed:
            "The VLCKit download was fine, but unpacking it or copying VLCKit.xcframework into Packages/VLCKit failed."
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
        case .vlckitDownloadFailed:
            "Check your internet connection and run scripts/fetch-vlckit.sh again. If VideoLAN moved the file, the URL at the top of the script needs updating."
        case .vlckitChecksumMismatch:
            "Run the script again. If it keeps failing, VideoLAN may have replaced the file: check download.videolan.org/cocoapods/prod before changing the checksum in the script."
        case .vlckitUnpackFailed:
            "Make sure there's at least 1 GB free and the Binge folder isn't read-only, then run scripts/fetch-vlckit.sh again."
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

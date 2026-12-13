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
//  • Scripts print BG-8xx codes; ErrorCatalogTests checks every code the
//    scripts mention is listed here.
//  • scripts/release.sh writes the public ERRORS.md from this file
//    (`Binge --print-error-list`), so the page on GitHub matches the app.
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
    case updates = 7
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
        case .updates: "Updates (BG-7xx)"
        case .setup: "Scripts, shown in Terminal (BG-8xx)"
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
    case folderAccessLost = "BG-206"
    case seriesFileInvalid = "BG-207"
    case seriesGuideUnavailable = "BG-208"

    // MARK: 3xx Watch progress
    case progressSaveFailed = "BG-301"
    case profileSaveFailed = "BG-302"

    // MARK: 5xx Artwork and TMDB
    case tmdbKeyRejected = "BG-501"
    case tmdbUnreachable = "BG-502"
    case tmdbUnexpectedReply = "BG-503"
    case artworkSaveFailed = "BG-504"

    // MARK: 6xx Settings and Keychain
    case keychainSaveFailed = "BG-601"
    case keychainReadFailed = "BG-602"

    // MARK: 7xx Updates
    case noUpdateSource = "BG-701"
    case badUpdateSource = "BG-702"
    case updateSourceUnreachable = "BG-703"
    case updateServerError = "BG-704"
    case updateInfoMalformed = "BG-705"
    case updateDownloadFailed = "BG-706"
    case updateUnpackFailed = "BG-707"
    case updateMissingApp = "BG-708"
    case updateWrongApp = "BG-709"
    case updateDamagedApp = "BG-710"
    case updateInstallerFailed = "BG-711"
    case updateSwapFailed = "BG-712"
    case updateStale = "BG-713"

    // MARK: 8xx Scripts (printed in Terminal, never shown in the app)
    case vlckitDownloadFailed = "BG-801"
    case vlckitChecksumMismatch = "BG-802"
    case vlckitUnpackFailed = "BG-803"
    case buildFailed = "BG-804"
    case installCopyFailed = "BG-805"
    case installSignFailed = "BG-806"
    case installOpenFailed = "BG-807"
    case releaseCodesMissing = "BG-808"
    case releaseVersionUsed = "BG-809"
    case releasePackagingFailed = "BG-810"
    case releaseNotesMissing = "BG-811"
    case releaseNotOnMain = "BG-812"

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
        case .folderAccessLost: "The iPad no longer lets Binge into this library folder"
        case .seriesFileInvalid: "A binge.json file has a mistake in it"
        case .seriesGuideUnavailable: "Couldn't copy the AI instructions"
        case .progressSaveFailed: "Couldn't save your watch progress"
        case .profileSaveFailed: "Couldn't save the profile change"
        case .tmdbKeyRejected: "TMDB didn't accept your API key"
        case .tmdbUnreachable: "Couldn't reach TMDB"
        case .tmdbUnexpectedReply: "TMDB sent a reply Binge didn't understand"
        case .artworkSaveFailed: "Couldn't save artwork"
        case .keychainSaveFailed: "Couldn't save your TMDB key in the Keychain"
        case .keychainReadFailed: "Couldn't read your TMDB key from the Keychain"
        case .noUpdateSource: "No update source is set"
        case .badUpdateSource: "The update source isn't a web link or file path"
        case .updateSourceUnreachable: "Couldn't reach the update source"
        case .updateServerError: "The update server returned an error"
        case .updateInfoMalformed: "The update information is damaged"
        case .updateDownloadFailed: "Couldn't download the update"
        case .updateUnpackFailed: "Couldn't unpack the downloaded update"
        case .updateMissingApp: "The downloaded update doesn't contain Binge"
        case .updateWrongApp: "The downloaded update is a different app"
        case .updateDamagedApp: "The downloaded update is damaged"
        case .updateInstallerFailed: "Couldn't start installing the update"
        case .updateSwapFailed: "Installing the update failed, so the previous version was kept"
        case .updateStale: "The download was an older version than announced"
        case .vlckitDownloadFailed: "Couldn't download VLCKit"
        case .vlckitChecksumMismatch: "The VLCKit download didn't match"
        case .vlckitUnpackFailed: "Couldn't unpack VLCKit"
        case .buildFailed: "Couldn't build Binge"
        case .installCopyFailed: "Couldn't copy Binge into Applications"
        case .installSignFailed: "Couldn't sign Binge for this Mac"
        case .installOpenFailed: "Binge was installed but didn't open"
        case .releaseCodesMissing: "The public error list is missing codes"
        case .releaseVersionUsed: "That version number is already released"
        case .releasePackagingFailed: "Couldn't package the release"
        case .releaseNotesMissing: "The release has no notes"
        case .releaseNotOnMain: "Releases go out from the main branch"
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
            "The folder you picked is already a library folder, or is inside one. Its videos would be scanned twice."
        case .scanFailed:
            "Something went wrong partway through scanning the folder, so some shows in it may be missing or out of date. Details shows the system's message."
        case .filesUnreadable:
            "Binge found these video files but couldn't read their first and last few kilobytes, which it uses to recognise a file after it's renamed or moved. They still play if they're readable later, but progress may not follow them if they're renamed."
        case .folderAccessLost:
            "iPadOS only lets Binge into folders you picked in the Files picker, and Binge keeps that permission between launches. This time iPadOS wouldn't give it back, often because the NAS share was removed from the Files app or the folder was renamed or deleted. Its shows stay in your library, marked unavailable, with their progress kept."
        case .seriesFileInvalid:
            "Binge found a binge.json, the optional file that describes a series or a whole media folder, but couldn't use it, or couldn't use some of the titles in it. The details list what's wrong and where. Until it's fixed, what it can't use keeps the details it had or goes by its file names."
        case .seriesGuideUnavailable:
            "Binge copies instructions for an AI assistant to write a binge.json. It couldn't: either its own copy of the instructions is missing, or you asked for one series and its files share a folder with other shows, so one binge.json there would claim them all."
        case .progressSaveFailed:
            "Binge couldn't write where you are in an episode, or which episodes you've watched, to its library file. Playback carries on, and Binge keeps trying every few seconds while you watch, but if it quits before a save works you may resume from an earlier point. This message only shows once until a save works again."
        case .profileSaveFailed:
            "Binge couldn't write a profile change (switching, adding, renaming or removing someone) to its library file, so it undid the change. Everyone's progress is as it was before."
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
        case .noUpdateSource:
            "Binge has nowhere to check for new versions: this build has no built-in update source and none is set in Binge → Update Source…."
        case .badUpdateSource:
            "The update source set in Binge → Update Source… isn't a web address (https://…) or a file path (/… or ~/…), so Binge can't read it."
        case .updateSourceUnreachable:
            "Binge couldn't connect to where it checks for new versions (normally raw.githubusercontent.com): the Mac is offline, GitHub is down, or a firewall, VPN or DNS filter is blocking it. Checks that run by themselves fail quietly, so you only see this after choosing Check for Updates."
        case .updateServerError:
            "The update source answered with an HTTP error (shown under Details): 404 when the file isn't there, 5xx when GitHub is having trouble."
        case .updateInfoMalformed:
            "Binge read the update information (latest.json), but it isn't in the expected format: a version, a download link and release notes."
        case .updateDownloadFailed:
            "Binge found a new version but couldn't download it, or couldn't save the download. Details has the address and the reason."
        case .updateUnpackFailed:
            "The download finished, but it couldn't be unzipped, so it's probably incomplete or damaged. Nothing was changed."
        case .updateMissingApp:
            "The downloaded zip doesn't have Binge.app inside it. Nothing was changed."
        case .updateWrongApp:
            "The app in the download isn't Binge (its bundle ID isn't com.jonpike.binge), so Binge refused to install it. Nothing was changed."
        case .updateDamagedApp:
            "Binge.app in the download is missing its program file, so it couldn't run. Nothing was changed."
        case .updateInstallerFailed:
            "Binge couldn't set up the temporary folder, or start the helper that replaces the app once Binge quits. Nothing was changed."
        case .updateSwapFailed:
            "After Binge quit, the helper couldn't move the old Binge aside or copy the new one in (the folder may be locked or read-only), so it put the previous version back. Details names the folder."
        case .updateStale:
            "The download held a different version from the one the update information announced. Right after a release GitHub can hand out an older cached file for a few minutes, and installing it would only offer the same update again. Nothing was changed."
        case .vlckitDownloadFailed:
            "scripts/fetch-vlckit.sh couldn't download the VLCKit playback engine from download.videolan.org."
        case .vlckitChecksumMismatch:
            "The downloaded VLCKit file's SHA-256 checksum isn't the one the script expects, so it may be corrupt or not VideoLAN's official file. The script threw it away."
        case .vlckitUnpackFailed:
            "The VLCKit download was fine, but unpacking it or copying VLCKit.xcframework into Packages/VLCKit failed."
        case .buildFailed:
            "xcodebuild stopped with an error while scripts/install.sh or scripts/release.sh was building Binge. The lines above the code in Terminal say why."
        case .installCopyFailed:
            "The installer couldn't create ~/Applications or copy Binge.app into it."
        case .installSignFailed:
            "Binge was copied into ~/Applications, but codesign couldn't sign it for this Mac, so macOS may refuse to open it."
        case .installOpenFailed:
            "Binge is in ~/Applications now, but macOS didn't open it."
        case .releaseCodesMissing:
            "scripts/release.sh found an error code in the app or the scripts that isn't on the public error list (ERRORS.md), so it stopped before publishing anything."
        case .releaseVersionUsed:
            "updates/latest.json already announces this version number. Releasing it again would give installed copies nothing new to install."
        case .releasePackagingFailed:
            "scripts/release.sh built Binge but couldn't zip it, couldn't write ERRORS.md or the update files in updates/, or the built app's version didn't match the project's."
        case .releaseNotesMissing:
            "scripts/release.sh needs a few words on what's new: they're shown in the update alert on every installed copy and on the GitHub release."
        case .releaseNotOnMain:
            "scripts/release.sh only runs on the main branch, so a release is always built from code that's on main (staging holds work that isn't approved yet)."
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
            "Nothing to fix: its movies and shows are already in your library. Picking a folder that contains your library folders is fine: they become part of it."
        case .scanFailed:
            "Check the drive or network connection and click Rescan. If it keeps happening, click Copy Error Details and look at the message."
        case .filesUnreadable:
            "Check your Synology user can read every file in the shared folder (files copied in by another user sometimes can't be read), then click Rescan."
        case .folderAccessLost:
            "In the Files app, check the NAS (or drive) is connected and the folder is still there. Then in Binge, open Settings → Library, tap Add Folder… and pick the same folder again. Its shows come back with their progress."
        case .seriesFileInvalid:
            "Click Copy Error Details and paste them to the AI assistant that wrote the file, and ask it to fix binge.json. Then click Rescan. Or delete the binge.json to go back to file names."
        case .seriesGuideUnavailable:
            "If the show shares a folder with others, move its files into a folder of their own and click Rescan (progress is kept). Otherwise reinstall Binge, or copy the instructions from SeriesFileGuide.md or MediaCatalogGuide.md on Binge's GitHub page."
        case .progressSaveFailed:
            "Check your Mac's disk isn't full. If the message comes back after you free up space, quit and reopen Binge; if it still happens, Copy Error Details shows the system's message."
        case .profileSaveFailed:
            "Check your disk isn't full, then try the change again. If it still fails, quit and reopen Binge; Copy Error Details shows the system's message."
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
        case .noUpdateSource, .badUpdateSource:
            "Choose Binge → Update Source… and clear the box to use the built-in source (Binge's GitHub page), or enter a web address or file path of a latest.json file."
        case .updateSourceUnreachable:
            "Check the Mac is online, then choose Binge → Check for Updates… again."
        case .updateServerError:
            "Try again in a few minutes. If it keeps happening, get the latest version from Binge → Binge on GitHub → Releases."
        case .updateInfoMalformed, .updateMissingApp, .updateWrongApp, .updateDamagedApp:
            "The published update is broken. Get the latest version from Binge → Binge on GitHub → Releases instead. (If you set your own Update Source, check that file.)"
        case .updateDownloadFailed, .updateUnpackFailed:
            "Check the Mac is online and the disk isn't full, then choose Check for Updates… again. If it keeps failing, get the latest version from Binge → Binge on GitHub → Releases."
        case .updateInstallerFailed:
            "Check the disk isn't full and try again. If it keeps happening, quit Binge and install by hand from Binge → Binge on GitHub → Releases."
        case .updateSwapFailed:
            "Make sure Binge is in ~/Applications or /Applications and that you can write to that folder (Finder → Get Info), then try again. Or install by hand from Binge → Binge on GitHub → Releases."
        case .updateStale:
            "Wait five minutes, then choose Binge → Check for Updates… again."
        case .vlckitDownloadFailed:
            "Check your internet connection and run scripts/fetch-vlckit.sh again. If VideoLAN moved the file, the URL at the top of the script needs updating."
        case .vlckitChecksumMismatch:
            "Run the script again. If it keeps failing, VideoLAN may have replaced the file: check download.videolan.org/cocoapods/prod before changing the checksum in the script."
        case .vlckitUnpackFailed:
            "Make sure there's at least 1 GB free and the Binge folder isn't read-only, then run scripts/fetch-vlckit.sh again."
        case .buildFailed:
            "Open Binge.xcodeproj in Xcode and build there to see the error in context. If VLCKit is missing, run scripts/fetch-vlckit.sh first. `xcode-select -p` should print a path inside Xcode.app; if it doesn't, run `sudo xcode-select -s /Applications/Xcode.app`."
        case .installCopyFailed:
            "Quit Binge if it's open, check the disk isn't full and that you own ~/Applications (Finder → Get Info), then run the installer again."
        case .installSignFailed:
            "Make sure the Xcode command line tools are installed (`xcode-select --install`), then run the installer again."
        case .installOpenFailed:
            "Open Binge yourself from ~/Applications. If macOS says it can't be opened, right-click it, choose Open, then Open again."
        case .releaseCodesMissing:
            "Add the missing codes to Binge/Errors/ErrorCatalog.swift, each with a title, meaning and fix, then run the release again. It rebuilds ERRORS.md from that file."
        case .releaseVersionUsed:
            "Give the release a new version number, e.g. `scripts/release.sh 1.1`. That also updates MARKETING_VERSION in the Xcode project."
        case .releasePackagingFailed:
            "Check the disk isn't full and that the Binge folder isn't read-only, then run the release again."
        case .releaseNotesMissing:
            "Write what's new in RELEASE_NOTES.txt in the Binge folder, or run UPDATE_NOTES=\"What changed\" scripts/release.sh."
        case .releaseNotOnMain:
            "Merge the work into main (git checkout main && git merge --ff-only staging), then run scripts/release.sh again."
        case .databaseOpenFailed:
            "Quit and reopen Binge. If it happens again, check the disk isn't full. As a last resort, quit Binge and move the Binge folder in ~/Library/Application Support to the Desktop: Binge starts a fresh library, and the moved folder keeps the old data."
        case .databaseSaveFailed:
            "Check your Mac's disk isn't full, then rescan or try the change again."
        case .unexpected:
            "Click Copy Error Details and paste them into an AI assistant along with this Error List (Copy Whole List). Restarting Binge usually gets you going again."
        }
    }
}

/// Shared wording for tooltips, the copyable list and the public ERRORS.md.
enum ErrorHelp {
    /// The public error list on GitHub, for people.
    static let publicListURL = URL(string: "https://github.com/jonpikereally/Binge/blob/main/ERRORS.md")!
    /// The same page as plain text, for AI assistants.
    static let plainTextListURL = URL(string: "https://raw.githubusercontent.com/jonpikereally/Binge/main/ERRORS.md")!

    /// Hover text on every piece of error text.
    static func tooltip(for code: ErrorCode) -> String {
        "Error \(code.rawValue). Check the Error List (Help → Binge Error List, or \(publicListURL.absoluteString)) for what this code means and how to fix it."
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

    /// The public ERRORS.md. scripts/release.sh writes it by running
    /// `Binge --print-error-list`, so never edit ERRORS.md by hand.
    static var markdown: String {
        func cell(_ text: String) -> String {
            text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
        }
        var lines = [
            "# Binge error codes",
            "",
            "Every error Binge shows has a code like `BG-101`. Find your code below to see what happened and what to try.",
            "",
            "**Getting help from an AI assistant:** click **Copy Error Details** on the error, then paste it into your assistant",
            "together with a link to this page (or its plain-text version:",
            "\(plainTextListURL.absoluteString)). The details include the code, what went wrong, and your Binge and",
            "macOS or iPadOS versions.",
            "",
            "Where errors show up:",
            "",
            "- **The error sheet** in Binge's window shows the code, plus **Open Error List** and **Copy Error Details** buttons.",
            "  Hovering over any of its text points you here.",
            "- **Quieter problems** show next to what they affect, with a **Details** button: a library folder in",
            "  Settings → Library, artwork in Settings → Artwork.",
            "- **Update checks** that run by themselves fail quietly; choosing **Binge → Check for Updates…** shows any problem.",
            "- **The scripts** (scripts/install.sh, scripts/release.sh, scripts/fetch-vlckit.sh and the Install Binge.command",
            "  in a download) print their code in Terminal.",
            "- Every error is also logged to `~/Library/Logs/Binge/Binge.log`.",
            "",
            "The same list is inside Binge: **Help → Binge Error List** on the Mac, **Settings → Help** on the iPad.",
            "",
            "<!-- Generated from Binge/Errors/ErrorCatalog.swift by scripts/release.sh. Don't edit by hand. -->",
        ]
        for area in ErrorArea.allCases {
            let codes = ErrorCode.allCases.filter { $0.area == area }
            guard !codes.isEmpty else { continue }
            lines += ["", "## \(area.name)", "", "| Code | What happened | What to try |", "|---|---|---|"]
            for code in codes {
                lines.append("| \(code.rawValue) | **\(cell(code.title)).** \(cell(code.meaning)) | \(cell(code.fix)) |")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

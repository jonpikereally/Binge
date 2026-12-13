# Binge error codes

Every error Binge shows has a code like `BG-101`. Find your code below to see what happened and what to try.

**Getting help from an AI assistant:** click **Copy Error Details** on the error, then paste it into your assistant
together with a link to this page (or its plain-text version:
https://raw.githubusercontent.com/jonpikereally/Binge/main/ERRORS.md). The details include the code, what went wrong, and your Binge and
macOS or iPadOS versions.

Where errors show up:

- **The error sheet** in Binge's window shows the code, plus **Open Error List** and **Copy Error Details** buttons.
  Hovering over any of its text points you here.
- **Quieter problems** show next to what they affect, with a **Details** button: a library folder in
  Settings → Library, artwork in Settings → Artwork.
- **Update checks** that run by themselves fail quietly; choosing **Binge → Check for Updates…** shows any problem.
- **The scripts** (scripts/install.sh, scripts/release.sh, scripts/fetch-vlckit.sh and the Install Binge.command
  in a download) print their code in Terminal.
- Every error is also logged to `~/Library/Logs/Binge/Binge.log`.

The same list is inside Binge: **Help → Binge Error List** on the Mac, **Settings → Help** on the iPad.

<!-- Generated from Binge/Errors/ErrorCatalog.swift by scripts/release.sh. Don't edit by hand. -->

## Playback (BG-1xx)

| Code | What happened | What to try |
|---|---|---|
| BG-101 | **Video file not found.** Binge couldn't find the file at the path shown. It was moved, renamed or deleted, or it's on a drive or NAS that isn't connected right now. | Check the file is still there in Finder. If it's on your NAS or an external drive, reconnect it (Finder → Go → Connect to Server…) and try again. |
| BG-102 | **Binge isn't allowed to read this file.** The file is there, but macOS or the NAS won't let Binge read it. | In System Settings → Privacy & Security → Files and Folders, allow Binge to use the drive or network volume. For a NAS file, check that your Synology user can read that shared folder. Get Info on the file in Finder shows its permissions. |
| BG-103 | **VLC couldn't open this file.** The playback engine (VLC) failed before the video started. The file may be damaged, still downloading or copying, or in a format VLC can't decode. | Try the same file in the VLC app. If it fails there too, the file is the problem: download or copy it again. The VLC message under Details often names the cause. |
| BG-104 | **Playback stopped unexpectedly.** The video started, but VLC hit an error partway through. Usually the NAS or drive disconnected, or the file is damaged from that point on. | Check your network or the drive, then open the file again. If it always stops at the same point, the file is damaged there. |
| BG-105 | **That isn't a video file.** You opened something that isn't a single video file, such as an app or a web link. Binge plays video files from your Mac or NAS. (Opening or dropping a folder adds it to your library instead.) | Choose a single video file (MKV, MP4, AVI and so on). |

## Library and scanning (BG-2xx)

| Code | What happened | What to try |
|---|---|---|
| BG-201 | **Library folder not connected.** The folder isn't there right now: usually the NAS is off or its shared folder isn't mounted, or an external drive is unplugged. Shows from it stay in your library, marked unavailable, and their progress is kept. If the folder is there but suddenly empty, Binge treats it the same way rather than forget everything in it. | Turn the NAS on, or plug the drive in, then click Connect (or use Finder → Go → Connect to Server…). Binge rescans by itself when the volume appears. If you emptied or deleted the folder on purpose, remove it in Settings → Library. |
| BG-202 | **Binge isn't allowed to read this library folder.** The folder is there, but macOS or the NAS won't let Binge look inside it. | In System Settings → Privacy & Security → Files and Folders, allow Binge to use the drive or network volumes. For a NAS folder, check that your Synology user can read that shared folder, then click Rescan. |
| BG-203 | **That folder is already in your library.** The folder you picked is already a library folder, or is inside one. Its videos would be scanned twice. | Nothing to fix: its movies and shows are already in your library. Picking a folder that contains your library folders is fine: they become part of it. |
| BG-204 | **Couldn't finish scanning a library folder.** Something went wrong partway through scanning the folder, so some shows in it may be missing or out of date. Details shows the system's message. | Check the drive or network connection and click Rescan. If it keeps happening, click Copy Error Details and look at the message. |
| BG-205 | **Some files couldn't be read.** Binge found these video files but couldn't read their first and last few kilobytes, which it uses to recognise a file after it's renamed or moved. They still play if they're readable later, but progress may not follow them if they're renamed. | Check your Synology user can read every file in the shared folder (files copied in by another user sometimes can't be read), then click Rescan. |
| BG-206 | **The iPad no longer lets Binge into this library folder.** iPadOS only lets Binge into folders you picked in the Files picker, and Binge keeps that permission between launches. This time iPadOS wouldn't give it back, often because the NAS share was removed from the Files app or the folder was renamed or deleted. Its shows stay in your library, marked unavailable, with their progress kept. | In the Files app, check the NAS (or drive) is connected and the folder is still there. Then in Binge, open Settings → Library, tap Add Folder… and pick the same folder again. Its shows come back with their progress. |
| BG-207 | **A binge.json file has a mistake in it.** Binge found a binge.json, the optional file that describes a series or a whole media folder, but couldn't use it, or couldn't use some of the titles in it. The details list what's wrong and where. Until it's fixed, what it can't use keeps the details it had or goes by its file names. | Click Copy Error Details and paste them to the AI assistant that wrote the file, and ask it to fix binge.json. Then click Rescan. Or delete the binge.json to go back to file names. |
| BG-208 | **Couldn't copy the AI instructions.** Binge copies instructions for an AI assistant to write a binge.json. It couldn't: either its own copy of the instructions is missing, or you asked for one series and its files share a folder with other shows, so one binge.json there would claim them all. | If the show shares a folder with others, move its files into a folder of their own and click Rescan (progress is kept). Otherwise reinstall Binge, or copy the instructions from SeriesFileGuide.md or MediaCatalogGuide.md on Binge's GitHub page. |

## Watch progress and saved data (BG-3xx)

| Code | What happened | What to try |
|---|---|---|
| BG-301 | **Couldn't save your watch progress.** Binge couldn't write where you are in an episode, or which episodes you've watched, to its library file. Playback carries on, and Binge keeps trying every few seconds while you watch, but if it quits before a save works you may resume from an earlier point. This message only shows once until a save works again. | Check your Mac's disk isn't full. If the message comes back after you free up space, quit and reopen Binge; if it still happens, Copy Error Details shows the system's message. |
| BG-302 | **Couldn't save the profile change.** Binge couldn't write a profile change (switching, adding, renaming or removing someone) to its library file, so it undid the change. Everyone's progress is as it was before. | Check your disk isn't full, then try the change again. If it still fails, quit and reopen Binge; Copy Error Details shows the system's message. |

## Artwork and TMDB (BG-5xx)

| Code | What happened | What to try |
|---|---|---|
| BG-501 | **TMDB didn't accept your API key.** TMDB (The Movie Database, where Binge gets posters and episode stills) said the key in Settings → Artwork isn't valid. It may be mistyped, cut short when pasted, or revoked. Until it's fixed, Binge shows frames from your video files instead. | On themoviedb.org, open Settings → API and copy either the API Key or the API Read Access Token (both work). Paste it into Binge → Settings → Artwork and click Save Key. |
| BG-502 | **Couldn't reach TMDB.** Binge couldn't connect to TMDB: the Mac is offline, TMDB is down, or a firewall, VPN or DNS filter is blocking api.themoviedb.org. Binge shows frames from your video files meanwhile and tries TMDB again a few minutes later. | Check the Mac is online and that themoviedb.org opens in a browser. Nothing else to do: Binge tries again by itself, or click Refresh All Artwork in Settings → Artwork. |
| BG-503 | **TMDB sent a reply Binge didn't understand.** TMDB answered, but not with what Binge expected: usually "too many requests" (HTTP 429) or a temporary server error (HTTP 5xx). Binge shows frames from your video files meanwhile and tries TMDB again a few minutes later. | Wait a few minutes; Binge tries again by itself. If it keeps happening, Copy Error Details shows TMDB's reply. |
| BG-504 | **Couldn't save artwork.** Binge got a poster, still or frame but couldn't save it in its artwork folder (~/Library/Caches/Binge/Artwork). The picture still shows, but Binge will have to fetch it again next time. | Check your Mac's disk isn't full, then click Refresh All Artwork in Settings → Artwork. |

## Settings and Keychain (BG-6xx)

| Code | What happened | What to try |
|---|---|---|
| BG-601 | **Couldn't save your TMDB key in the Keychain.** macOS wouldn't let Binge store the key in your login keychain, so it wasn't saved. Usually the keychain is locked, or the request was denied. | Open Keychain Access and make sure the login keychain is unlocked, then click Save Key again. Copy Error Details shows macOS's reason. |
| BG-602 | **Couldn't read your TMDB key from the Keychain.** Binge has a TMDB key in your Keychain but macOS didn't let it read the key, usually because Deny was clicked when macOS asked. (Because Binge isn't signed with a developer certificate, macOS asks again after each new build.) Binge shows frames from your video files until it can read the key. | Quit and reopen Binge, and when macOS asks whether Binge may use "Binge TMDB key", click Always Allow. Or paste the key into Settings → Artwork again and click Save Key. |

## Updates (BG-7xx)

| Code | What happened | What to try |
|---|---|---|
| BG-701 | **No update source is set.** Binge has nowhere to check for new versions: this build has no built-in update source and none is set in Binge → Update Source…. | Choose Binge → Update Source… and clear the box to use the built-in source (Binge's GitHub page), or enter a web address or file path of a latest.json file. |
| BG-702 | **The update source isn't a web link or file path.** The update source set in Binge → Update Source… isn't a web address (https://…) or a file path (/… or ~/…), so Binge can't read it. | Choose Binge → Update Source… and clear the box to use the built-in source (Binge's GitHub page), or enter a web address or file path of a latest.json file. |
| BG-703 | **Couldn't reach the update source.** Binge couldn't connect to where it checks for new versions (normally raw.githubusercontent.com): the Mac is offline, GitHub is down, or a firewall, VPN or DNS filter is blocking it. Checks that run by themselves fail quietly, so you only see this after choosing Check for Updates. | Check the Mac is online, then choose Binge → Check for Updates… again. |
| BG-704 | **The update server returned an error.** The update source answered with an HTTP error (shown under Details): 404 when the file isn't there, 5xx when GitHub is having trouble. | Try again in a few minutes. If it keeps happening, get the latest version from Binge → Binge on GitHub → Releases. |
| BG-705 | **The update information is damaged.** Binge read the update information (latest.json), but it isn't in the expected format: a version, a download link and release notes. | The published update is broken. Get the latest version from Binge → Binge on GitHub → Releases instead. (If you set your own Update Source, check that file.) |
| BG-706 | **Couldn't download the update.** Binge found a new version but couldn't download it, or couldn't save the download. Details has the address and the reason. | Check the Mac is online and the disk isn't full, then choose Check for Updates… again. If it keeps failing, get the latest version from Binge → Binge on GitHub → Releases. |
| BG-707 | **Couldn't unpack the downloaded update.** The download finished, but it couldn't be unzipped, so it's probably incomplete or damaged. Nothing was changed. | Check the Mac is online and the disk isn't full, then choose Check for Updates… again. If it keeps failing, get the latest version from Binge → Binge on GitHub → Releases. |
| BG-708 | **The downloaded update doesn't contain Binge.** The downloaded zip doesn't have Binge.app inside it. Nothing was changed. | The published update is broken. Get the latest version from Binge → Binge on GitHub → Releases instead. (If you set your own Update Source, check that file.) |
| BG-709 | **The downloaded update is a different app.** The app in the download isn't Binge (its bundle ID isn't com.jonpike.binge), so Binge refused to install it. Nothing was changed. | The published update is broken. Get the latest version from Binge → Binge on GitHub → Releases instead. (If you set your own Update Source, check that file.) |
| BG-710 | **The downloaded update is damaged.** Binge.app in the download is missing its program file, so it couldn't run. Nothing was changed. | The published update is broken. Get the latest version from Binge → Binge on GitHub → Releases instead. (If you set your own Update Source, check that file.) |
| BG-711 | **Couldn't start installing the update.** Binge couldn't set up the temporary folder, or start the helper that replaces the app once Binge quits. Nothing was changed. | Check the disk isn't full and try again. If it keeps happening, quit Binge and install by hand from Binge → Binge on GitHub → Releases. |
| BG-712 | **Installing the update failed, so the previous version was kept.** After Binge quit, the helper couldn't move the old Binge aside or copy the new one in (the folder may be locked or read-only), so it put the previous version back. Details names the folder. | Make sure Binge is in ~/Applications or /Applications and that you can write to that folder (Finder → Get Info), then try again. Or install by hand from Binge → Binge on GitHub → Releases. |
| BG-713 | **The download was an older version than announced.** The download held a different version from the one the update information announced. Right after a release GitHub can hand out an older cached file for a few minutes, and installing it would only offer the same update again. Nothing was changed. | Wait five minutes, then choose Binge → Check for Updates… again. |

## Scripts, shown in Terminal (BG-8xx)

| Code | What happened | What to try |
|---|---|---|
| BG-801 | **Couldn't download VLCKit.** scripts/fetch-vlckit.sh couldn't download the VLCKit playback engine from download.videolan.org. | Check your internet connection and run scripts/fetch-vlckit.sh again. If VideoLAN moved the file, the URL at the top of the script needs updating. |
| BG-802 | **The VLCKit download didn't match.** The downloaded VLCKit file's SHA-256 checksum isn't the one the script expects, so it may be corrupt or not VideoLAN's official file. The script threw it away. | Run the script again. If it keeps failing, VideoLAN may have replaced the file: check download.videolan.org/cocoapods/prod before changing the checksum in the script. |
| BG-803 | **Couldn't unpack VLCKit.** The VLCKit download was fine, but unpacking it or copying VLCKit.xcframework into Packages/VLCKit failed. | Make sure there's at least 1 GB free and the Binge folder isn't read-only, then run scripts/fetch-vlckit.sh again. |
| BG-804 | **Couldn't build Binge.** xcodebuild stopped with an error while scripts/install.sh or scripts/release.sh was building Binge. The lines above the code in Terminal say why. | Open Binge.xcodeproj in Xcode and build there to see the error in context. If VLCKit is missing, run scripts/fetch-vlckit.sh first. `xcode-select -p` should print a path inside Xcode.app; if it doesn't, run `sudo xcode-select -s /Applications/Xcode.app`. |
| BG-805 | **Couldn't copy Binge into Applications.** The installer couldn't create ~/Applications or copy Binge.app into it. | Quit Binge if it's open, check the disk isn't full and that you own ~/Applications (Finder → Get Info), then run the installer again. |
| BG-806 | **Couldn't sign Binge for this Mac.** Binge was copied into ~/Applications, but codesign couldn't sign it for this Mac, so macOS may refuse to open it. | Make sure the Xcode command line tools are installed (`xcode-select --install`), then run the installer again. |
| BG-807 | **Binge was installed but didn't open.** Binge is in ~/Applications now, but macOS didn't open it. | Open Binge yourself from ~/Applications. If macOS says it can't be opened, right-click it, choose Open, then Open again. |
| BG-808 | **The public error list is missing codes.** scripts/release.sh found an error code in the app or the scripts that isn't on the public error list (ERRORS.md), so it stopped before publishing anything. | Add the missing codes to Binge/Errors/ErrorCatalog.swift, each with a title, meaning and fix, then run the release again. It rebuilds ERRORS.md from that file. |
| BG-809 | **That version number is already released.** updates/latest.json already announces this version number. Releasing it again would give installed copies nothing new to install. | Give the release a new version number, e.g. `scripts/release.sh 1.1`. That also updates MARKETING_VERSION in the Xcode project. |
| BG-810 | **Couldn't package the release.** scripts/release.sh built Binge but couldn't zip it, couldn't write ERRORS.md or the update files in updates/, or the built app's version didn't match the project's. | Check the disk isn't full and that the Binge folder isn't read-only, then run the release again. |
| BG-811 | **The release has no notes.** scripts/release.sh needs a few words on what's new: they're shown in the update alert on every installed copy and on the GitHub release. | Write what's new in RELEASE_NOTES.txt in the Binge folder, or run UPDATE_NOTES="What changed" scripts/release.sh. |
| BG-812 | **Releases go out from the main branch.** scripts/release.sh only runs on the main branch, so a release is always built from code that's on main (staging holds work that isn't approved yet). | Merge the work into main (git checkout main && git merge --ff-only staging), then run scripts/release.sh again. |

## General (BG-9xx)

| Code | What happened | What to try |
|---|---|---|
| BG-901 | **Couldn't open Binge's library.** The file where Binge keeps your library and watch progress (~/Library/Application Support/Binge/Library.store) couldn't be opened. Binge is running with a temporary library, so nothing you do now will be saved. | Quit and reopen Binge. If it happens again, check the disk isn't full. As a last resort, quit Binge and move the Binge folder in ~/Library/Application Support to the Desktop: Binge starts a fresh library, and the moved folder keeps the old data. |
| BG-902 | **Couldn't save library changes.** Binge couldn't write the latest library changes to disk. They'll be lost when Binge quits unless a later save works. | Check your Mac's disk isn't full, then rescan or try the change again. |
| BG-999 | **Something unexpected went wrong.** Binge hit a situation its code didn't plan for. This is a bug, not something you did. | Click Copy Error Details and paste them into an AI assistant along with this Error List (Copy Whole List). Restarting Binge usually gets you going again. |

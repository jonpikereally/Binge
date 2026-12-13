# Binge

A personal "Netflix" for TV shows stored as local files (Mac or Synology NAS over SMB),
built on VLC's playback engine. Native macOS app: Swift + SwiftUI, macOS 15+, Apple silicon only.
There's an iPad version too (iPadOS 18+), built from the same code: see [Binge on iPad](#binge-on-ipad).
Personal use; not sandboxed, not notarized. MIT licence (VLCKit itself is LGPL).

## Get Binge

Needs a Mac with Apple silicon (M1 or later) and macOS 15 or newer.

1. Download the latest **Binge-x.y.zip** from [Releases](https://github.com/jonpikereally/Binge/releases/latest)
   and double-click it to unzip.
2. In the **Binge** folder, double-click **Install Binge.command**. It copies Binge into your
   Applications folder (in your home folder) and opens it. If macOS says it can't be opened, right-click
   it, choose **Open**, then **Open** again.
3. From then on Binge keeps itself up to date: **Binge → Check for Updates…**, and it checks by itself
   every few hours.

## Using it

- **Add your shows:** Settings → Library → add the folders your TV shows are in, on the Mac, a drive or
  a NAS. Binge works out shows, seasons and episodes from the file and folder names
  (e.g. `Severance/Season 1/Severance S01E02.mkv`).
- **Watch:** Home shows **Continue Watching** and **Next Up**. Binge remembers where you stopped in every
  episode and offers the next one when an episode ends.
- **Profiles:** add everyone who watches with the profile menu at the top right → Add or Edit Profiles….
  Each person gets their own progress, and Binge asks who's watching when it opens.
- **Keep watching while you browse:** the player's Back button shrinks the video into the corner of
  the library, still playing. Click it for the full player, or ✕ to stop.
- **Player keys:** Space play/pause · ← → 10 seconds · ↓ ↑ 1 minute · F full screen · M mute. Click the
  video to play or pause (you can turn that off in Settings → Playback); double-click for full screen.
- **Series details from an AI assistant (optional):** open a show, click ⋯ → Copy AI Instructions for
  This Series, and paste it to an assistant that can read the folder (Claude Code, Codex…). It writes a
  `binge.json` there; click Rescan and Binge shows its summaries, air dates, cast and titles.
- **Artwork (optional):** add a free TMDB key in Settings → Artwork for posters and episode stills.
  Without one, Binge uses frames from your videos.
- **Something went wrong?** Every error has a code like BG-201. Look it up in [ERRORS.md](ERRORS.md)
  or Help → Binge Error List.

Nothing leaves your Mac except artwork lookups (only if you add a TMDB key) and the update check.

## Binge on iPad

The iPad app is the same Binge: the same library, player, Continue Watching, artwork and error codes.
It keeps its own library and progress, separate from the Mac's.

**Installing it.** iPads only install apps through Apple, so Binge goes on from Xcode on your Mac:

1. On the Mac: Xcode → Settings → Accounts, and sign in with your Apple ID.
2. On the iPad: Settings → Privacy & Security → Developer Mode → on (the iPad restarts). The option
   only appears after the iPad has been plugged into a Mac running Xcode once.
3. Plug the iPad in, open `Binge.xcodeproj`, and pick the **BingeiPad** scheme and your iPad at the top
   of the window.
4. Click the **BingeiPad** target → Signing & Capabilities → Team: pick your name.
5. Press **⌘R**. The first time, the iPad asks you to trust the developer: Settings → General →
   VPN & Device Management → your Apple ID → Trust.

How long it lasts: with a free Apple ID, 7 days, then press ⌘R again. With a paid Apple Developer
account ($99 a year), a year. To update, pull the new code and press ⌘R again; your library and
progress are kept.

**Your NAS.** In the Files app, tap ⋯ → Connect to Server, enter your Synology's address
(e.g. `smb://192.168.1.20`) and sign in. Then in Binge: Add Folder… → your NAS under Shared → the TV
shows folder. Binge remembers the folder between launches; if iPadOS ever stops letting it in, the
folder shows error BG-206 and you add it again (progress is kept).

**What's different from the Mac:**
- Tap the video to play or pause (Settings → Playback can turn that off). A keyboard on the iPad uses
  the Mac's keys.
- Settings is the gear button. Settings → About has the version, build and the error list.
- No Check for Updates: updates come from Xcode.
- Binge rescans your folders each time you come back to it, and pauses when you leave it.

---

The rest of this page is for building Binge from source.

## First-time setup

From the Binge folder:

```bash
./scripts/fetch-vlckit.sh
open Binge.xcodeproj
```

`fetch-vlckit.sh` downloads VideoLAN's official VLCKit builds: VLCKit for macOS (about 95 MB)
and MobileVLCKit for the iPad (about 220 MB, 1 GB unpacked). It checks their SHA-256 and unpacks
them into `Packages/VLCKit/`. Both are needed to build either app, because Xcode loads the whole
package. Neither framework is in git, and the script tells Dropbox not to sync them. Re-run the
script after cloning, or whenever a version line changes.

In Xcode: the **Binge** scheme is the Mac app (**⌘R** runs it, **⌘U** runs the tests), the
**BingeiPad** scheme is the iPad app. The tests run on the Mac; nearly all the code they cover is
shared with the iPad.

## Installing your everyday copy

```bash
./scripts/install.sh
```

Builds Binge (Release, Apple silicon) in a temporary folder, quits Binge if it's open, installs it as
`~/Applications/Binge.app` and opens it. Run it again after pulling new code. macOS may ask once more
before the new build can use your TMDB key (Always Allow) or your NAS and drives (Allow).

## Updates

Binge updates itself from this repo, like Jon's other apps:

- 5 seconds after launch and every 6 hours it reads
  `https://raw.githubusercontent.com/jonpikereally/Binge/main/updates/latest.json`
  (`{"version", "url", "notes"}`). These checks fail quietly; the problem only goes to the log.
- When a newer version is out, **Binge → Check for Updates…** reads **⬆︎ Install Update to vX…** and the
  Dock icon gets a ↑ badge. A check that finds nothing says "Binge is up to date".
- Installing shows the version and notes, then downloads the zip and checks it: the bundle ID must be
  `com.jonpike.binge` and the version must be the one announced (GitHub can serve an old cached file
  for a few minutes after a release: BG-713). A script then waits for Binge to quit, swaps the app
  (putting the old one back if the copy fails: BG-712), and reopens it. A copy opened straight from
  Downloads (App Translocation) is installed into `~/Applications` instead.
- **Binge → Update Source…** points one Mac at a different `latest.json`, a web address or a file
  path; empty means the built-in one. **Binge → Binge on GitHub** opens this repo.
- The repo has to be **public**: raw.githubusercontent.com and release downloads give a 404 for a
  private repo (BG-704).

`Binge/Updates/Updater.swift` has all of it; `UpdaterTests` checks the version comparison, the feed and
each way a download can be refused.

## Releasing

1. On `main`, write what's new in `RELEASE_NOTES.txt`.
2. Run `./scripts/release.sh 1.1` (with the new version number). It sets `MARKETING_VERSION`, builds,
   rebuilds `ERRORS.md` from the catalogue, makes `Binge-1.1.zip` (the app, "Install Binge.command" and a
   README) in a temporary folder, and writes `updates/latest.json` last.
3. Paste the one command it prints. It commits and pushes, uploads the zip as GitHub release `v1.1`,
   and only then pushes `latest.json`, so no copy is offered an update it can't download.

The zip goes to GitHub Releases, not into git, because VLCKit makes Binge about 90 MB: committing every
release would make the repo (and its Dropbox copy) grow by tens of MB each time. `latest.json`'s `url`
is the release's download address.

## Playback engine: VLCKit 3.7.4

- **Why 3.x:** VLCKit 4 is still alpha (4.0.0-a27 in Dec 2026). 3.x is the stable line VLC.app uses.
- **Why not CocoaPods:** its central index went read-only on 2026-12-02, so the pod is frozen at an old build.
- **How it's added:** a local Swift package (`Packages/VLCKit/Package.swift`) wraps the xcframework.
  When VLCKit 4 is stable, replace it with VideoLAN's own package
  (https://code.videolan.org/videolan/VLCKit). The product name stays `VLCKit`, but the API changes.
- **Quirks:** VLCKit 3.7.4 doesn't report states the way their names suggest. `PlayerController.swift`
  ("Reacting to VLC") explains what it actually sends and how Binge copes. `PlayerPlaybackTests`
  checks this against real files.

## Project layout

```
Binge/
  App/        entry point, menus, About panel, version/build info
  Updates/    Updater: Check for Updates, Update Source…, the swap script
  Player/     PlayerController (wraps VLCMediaPlayer), video view, controls, keyboard,
              audio/subtitle tracks (MediaTracks), the up-next card (UpNextView)
  Home/       the home screen: HomeRows (what goes in each row), cards, HomeView
  Artwork/    Artwork (where each picture comes from), TMDB client and matcher, FrameGrabber,
              ArtworkCache, the Keychain store, poster/still views
  Library/    SwiftData models, EpisodeParser, LibraryScanner, Library, library screens
  Progress/   ProgressRules (watched threshold, resume point), WatchProgress, progress views
  Profiles/   who's watching: the records, switching, the picker, toolbar menu and settings
  Settings/   Settings window (Library folders, Profiles, Playback, Artwork)
  Errors/     ErrorCatalog.swift (every BG- code), error sheet, Error List window, log
  Support/    small helpers: time formatting, open panels and pickers, Platform (Mac/iPad
              differences), FolderAccess (the iPad's saved folder permissions)
BingeiPad/    the iPad app's own files: its entry point, the Settings sheet, Settings → About.
              Everything else comes from Binge/; Mac-only files there are wrapped in #if os(macOS)
BingeTests/   Swift Testing tests + Fixtures/ (tiny sample MKV, one with extra audio and
              subtitle tracks, and a corrupt one)
Packages/VLCKit/  local package; VLCKit.xcframework and MobileVLCKit.xcframework are fetched, not committed
scripts/      fetch-vlckit.sh, install.sh, release.sh, stamp-build.sh,
              tmdb-stand-in.py (a fake TMDB for trying artwork), make-icon.swift (draws the app icon)
updates/      latest.json, the update feed every installed copy reads
ERRORS.md     the public error list, generated from ErrorCatalog.swift by release.sh
```

The app icon (a stack of episodes, the front one playing) is drawn in code by `scripts/make-icon.swift`,
which writes every Mac size, plus the iPad's single 1024 px square, into `Assets.xcassets/AppIcon.appiconset`:

```bash
swiftc -o /tmp/make-icon scripts/make-icon.swift && /tmp/make-icon Binge/Assets.xcassets/AppIcon.appiconset
```

## The library

- **Library folders** are added in Settings → Library, with File → Add Library Folder… (⇧⌘O), by
  dropping a folder on the window, or by opening one with Binge. They're rescanned at launch, when
  a NAS share mounts or unmounts, and with File → Rescan Library (⌘R).
- **Parsing:** `EpisodeParser.swift` explains which names it understands (S01E02, 1x02,
  "Season 1/Episode 2", season packs, specials and more). Videos in a show's Extras, Featurettes,
  Interviews or similar folder go under its **Specials**, numbered by name. Every rule has an example in
  `EpisodeParserTests`; add one there first when teaching it a new style. Files it can't place go to
  **Unsorted**, where Fix… sets the show, season and episode by hand. Rescans keep hand-set details.
- **File identity:** each file gets a fingerprint (SHA-256 of its size plus its first and last
  64 KB), so a renamed or moved file keeps its record and its watch progress.
- **Nothing is wiped:** an unmounted NAS share, or one that suddenly looks empty, is shown as
  not connected (BG-201) and its shows stay, greyed out. Deleted files are only marked missing.
- **Where it's stored:** `~/Library/Application Support/Binge/Library.store`. To try something on a
  separate library without touching yours, start Binge from Terminal with a different store file:

```bash
open -a Binge --args -LibraryStorePath /tmp/binge-test/Library.store
```

## Movies and categories

- **Categories:** Home has a row for each (Movies, TV Shows, Comedy Specials, Documentaries, then any
  others A–Z). **See All** opens the whole category, with search, a genre filter and a choice of order.
  With only one category, Home shows all of it instead.
- **Without a binge.json,** folder names decide: videos in a Movies, Documentaries or Comedy Specials
  folder (and similar names) are movies unless they have a season in their name. `MovieParser.swift`
  reads the title and year.
- **With one,** an AI assistant sorts the whole folder: Settings → Library → **Copy AI Instructions** (or
  File → Copy AI Instructions), paste it to an assistant that can read the folder, then Rescan.
  [MediaCatalogGuide.md](Binge/Library/MediaCatalogGuide.md) is the format and the instructions. It lists
  movies by file and series by folder, with a category for each, and can hide junk videos.
- **A mistake** in one title leaves only that title out (BG-207). Titles it doesn't list go by their names.
- **Under the hood** a movie is a `Show` with `isMovie`: season 1 is the movie (or its parts), season 0 its
  extras. So progress, profiles and artwork work as they do for episodes.
- **Adding a folder that contains library folders** takes them in, with all their progress.

## Series files (binge.json)

- **What:** an optional `binge.json` in a series' folder, describing the series and which video is which
  episode. [SeriesFileGuide.md](Binge/Library/SeriesFileGuide.md) is both the format and the
  instructions to give an AI assistant; the app bundles it for ⋯ → Copy AI Instructions.
- **Covers** every video in its folder and below; the nearest one above a video wins. Binge never writes one.
- **Order of trust:** Edit Episode Info, then binge.json, then file names. A video is matched by `file`,
  or by season and episode if it's been renamed since. Videos it doesn't list go by their file names.
- **Mistakes** show on the home screen (BG-207) with every problem listed, ready to paste back to the
  assistant. Meanwhile shows keep the details they had. Deleting the file goes back to file names.

## Home screen

- **Continue Watching:** episodes you're partway through, most recently played first, with a
  progress bar. Click to resume. A show appears once for each episode you stopped partway. To take one
  out, point at it and click ✕, or right-click → **Remove from Continue Watching** (touch and hold on
  the iPad). That episode then starts from the beginning next time.
- **Next Up:** for each show you've started, the first unwatched episode after the furthest one
  you've watched (rewatching an early episode doesn't send you back). Specials don't count. A show
  drops out when that episode is already in Continue Watching or you're caught up.
- **Categories:** see [Movies and categories](#movies-and-categories). Each show's page has a Play / Resume button
  for the right episode.
- The rules live in `HomeRows.swift`, with examples in `HomeRowsTests`. Right-click a card for the
  watched marks and Go to Show.

## Player

- **Keys:** Space play/pause · ← → 10 seconds · ↓ ↑ 1 minute · F full screen · Esc leave full
  screen · M mute. They're handled in `PlayerKeyboard.swift` and never fire while you type in a field.
- **Mini player:** going back while something plays keeps it going in the library's corner
  (`MiniPlayerView`); if it's paused or finished, Back closes it. Playing another episode replaces it at
  full size, and the next episode of an autoplaying show stays in the corner.
- **Playback menu:** everything the controls do (play/pause, skips, Start Over, Next Episode, Audio ▸,
  Subtitles ▸, Mute, Back to Library, Stop), greyed out when nothing is playing.
- **Audio and subtitles:** the captions button in the controls, or Playback → Audio / Subtitles. Your
  last choice is remembered per show and picked again in its other episodes: the same track name if
  there is one, else the same title ("Commentary"), else the same language. Turning subtitles off
  is remembered too. `MediaTracks.swift` has the rules; `TrackMatcherTests` checks them.
- **Clicking the video** plays or pauses it; double-click is full screen. Turn off Settings → Playback →
  "Click the video to play or pause" to have a click only bring the controls back.
- **Next episode:** when an episode ends, a card offers the next one in the show ("Next episode in
  10s", with Play Now and Cancel). Specials lead only to specials. Turn off Settings → Playback →
  "Play the next episode automatically" to have the card wait for you instead. The ⏭ button in the
  controls and Playback → Next Episode skip straight to it.

## Artwork

- **Where pictures come from:** with a TMDB key (Settings → Artwork), posters and episode stills
  come from TMDB. Without one, for shows TMDB doesn't have, and while it's offline, Binge grabs a
  frame from the file instead: a third of the way into the first episode for a poster (with the
  show's name over it), a fifth of the way in for a still. Coloured tiles show until a picture is
  ready. `Artwork.swift` has the order of steps.
- **The key:** either the API Key or the API Read Access Token from themoviedb.org → Settings → API.
  Save Key checks it with TMDB first, then keeps it in your login keychain ("Binge TMDB key").
  Because Binge is signed to run locally, macOS asks once after each new build before Binge can
  read it: click Always Allow. It's only read when artwork is needed, never just for opening Settings.
- **Picking the show:** the folder's year and country decide between shows with the same name
  ("Doctor Who (2005)", "The Office (US)"). A show whose name doesn't match is left on frames rather
  than given a wrong poster. `TMDBMatcher` (in `TMDB.swift`) has the rules; `TMDBMatcherTests` checks them.
- **Saved on disk:** `~/Library/Caches/Binge/Artwork`, so each picture is fetched or grabbed once.
  Settings → Artwork → Refresh All Artwork forgets everything, including which TMDB show each
  folder matched. Removing the key keeps what TMDB already gave.
- **Problems** (BG-501 to 504, 601, 602) show in Settings → Artwork (with a Details button) and the
  log, never as a pop-up; frames are used meanwhile and TMDB is tried again after 5 minutes.
- **Trying it without a real key:** `scripts/tmdb-stand-in.py` is a stand-in TMDB server that knows
  Doctor Who, Severance and The Office. Run it in one Terminal window, then start Binge pointed at it
  from another. The key given with `-TMDBTestKey` is kept in memory only and only ever sent to the
  stand-in, never to TMDB or your Keychain:

```bash
python3 scripts/tmdb-stand-in.py
```

```bash
open -a Binge --args -LibraryStorePath /tmp/binge-test/Library.store -TMDBTestServer http://127.0.0.1:8799 -TMDBTestKey binge-test-key-0000
```

## Watch progress

- **Saved** every 5 seconds while playing, and when you pause, reach the end, go back to the library,
  close the window, open another file or quit. A file closed before it started playing changes nothing.
- **Watched** at 92 % or with 2 minutes left, whichever comes first (Settings → Playback changes both).
  The minutes rule only counts past halfway, so short extras aren't marked straight away.
  `ProgressRules.swift` has every rule; `ProgressRulesTests` checks them.
- **Resume:** clicking an episode carries on where you stopped (not if that was in the first 10
  seconds). "Resumed at 12:34 · Start Over" shows for the first 10 seconds. Watched episodes start
  from the beginning. Opening a library file from Finder or File → Open Video… resumes too.
- **By hand:** right-click an episode for Play from Beginning and Mark as Watched / Unwatched; each
  season header's ⋯ menu marks the whole season.

## Profiles

- **Shared:** the library, artwork and settings. **Each person's own:** saved places, watched marks,
  Continue Watching, Next Up, and audio and subtitle choices.
- **First run:** Binge makes one profile, "Me", holding whatever progress was already there.
- **Switching** stops the player (saving the place), then swaps progress in a single save: the active
  person's lives on the `Episode` and `Show` records, everyone else's in `SavedProgress` and `SavedTracks`.
  If the save fails, nothing changes (BG-302).
- **No passwords**, and each Mac or iPad has its own profiles. A file opened from Finder while Binge is
  asking who's watching counts for whoever watched last.

## Error codes

Every error the user can see has a code `BG-` + 3 digits, grouped by area:

| Range | Area |
|---|---|
| 1xx | Playback |
| 2xx | Library and scanning |
| 3xx | Watch progress and saved data |
| 4xx | Home screen |
| 5xx | Artwork and TMDB |
| 6xx | Settings and Keychain |
| 7xx | Updates |
| 8xx | Scripts (printed in Terminal) |
| 9xx | General |

**`Binge/Errors/ErrorCatalog.swift` is the only list.** Its switches are exhaustive, so a new
code won't compile until it has a title, a meaning and a fix. The Error List window
(Help → Binge Error List), the tooltips and "Copy Error Details" all read from it. Never
renumber or reuse a code. Errors are also logged to `~/Library/Logs/Binge/Binge.log`.

The public copy is [ERRORS.md](ERRORS.md) (plain text for AI assistants:
https://raw.githubusercontent.com/jonpikereally/Binge/main/ERRORS.md). Tooltips and copied details
link to it, and Help → Binge Error List Online opens it. Don't edit it by hand: `release.sh` rewrites it
with `Binge --print-error-list`, and stops if any code in the app or the scripts is missing (BG-808).
To refresh it without releasing, run the built app with that flag:

```bash
"$HOME/Applications/Binge.app/Contents/MacOS/Binge" --print-error-list > ERRORS.md
```

## Build number and date

The "Stamp build number and date" build phase runs `scripts/stamp-build.sh`, which generates
`BuildInfo.generated.swift` on every build:

- **Build number:** git commit count.
- **Commit:** short hash, with `+` if there were uncommitted changes.
- **Build date/time.**

Binge → About Binge shows all three. Before the first commit it shows build 0.

## Git workflow

- `main` is what has been approved.
- `staging` is where each milestone is built.
- When a milestone is OK'd, it's merged into `main` (fast-forward) and pushed to github.com/jonpikereally.

## Milestones

1. ✅ Project + VLCKit playing a single file
2. ✅ Library scanning + filename parsing
3. ✅ Progress tracking + resume
4. ✅ Home screen rows
5. ✅ Player polish + autoplay next
6. ✅ Artwork (TMDB + frame grabs)

Since then: the app icon, Check for Updates, the public error list, `install.sh` and `release.sh`.

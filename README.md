# Binge

A personal "Netflix" for TV shows stored as local files (Mac or Synology NAS over SMB),
built on VLC's playback engine. Native macOS app: Swift + SwiftUI, macOS 15+, Apple silicon only.
Personal use; not sandboxed, not notarized.

## First-time setup

From the Binge folder:

```bash
./scripts/fetch-vlckit.sh
open Binge.xcodeproj
```

`fetch-vlckit.sh` downloads VideoLAN's official VLCKit build for macOS (about 95 MB),
checks its SHA-256 and unpacks it into `Packages/VLCKit/`. That framework is not in git,
and the script tells Dropbox not to sync it. Re-run the script after cloning, or whenever
its version line changes.

In Xcode: **⌘R** runs the app, **⌘U** runs the tests.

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
  Player/     PlayerController (wraps VLCMediaPlayer), video view, controls, keyboard
  Errors/     ErrorCatalog.swift (every BG- code), error sheet, Error List window, log
  Support/    small helpers (time formatting, open panel)
BingeTests/   Swift Testing tests + Fixtures/ (tiny sample MKV and a corrupt one)
Packages/VLCKit/  local package; VLCKit.xcframework is fetched, not committed
scripts/      fetch-vlckit.sh, stamp-build.sh
```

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
| 8xx | Setup scripts (printed in Terminal) |
| 9xx | General |

**`Binge/Errors/ErrorCatalog.swift` is the only list.** Its switches are exhaustive, so a new
code won't compile until it has a title, a meaning and a fix. The Error List window
(Help → Binge Error List), the tooltips and "Copy Error Details" all read from it. Never
renumber or reuse a code. Errors are also logged to `~/Library/Logs/Binge/Binge.log`.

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
2. Library scanning + filename parsing
3. Progress tracking + resume
4. Home screen rows
5. Player polish + autoplay next
6. Artwork (TMDB + frame grabs)

#!/bin/zsh
#
# release.sh — builds a Binge release that every installed copy can update to
# with Binge → Check for Updates….
#
#   ./scripts/release.sh 1.1     sets the version (MARKETING_VERSION) and builds it
#   ./scripts/release.sh         builds the version the project already has
#
# The release notes come from UPDATE_NOTES="…" if set, otherwise RELEASE_NOTES.txt.
#
# It writes:
#   ERRORS.md            the public error list, rebuilt from ErrorCatalog.swift
#   updates/latest.json  what installed copies read, pointing at the GitHub release
#   Binge-<version>.zip  Binge.app, "Install Binge.command" and README.txt, in a
#                        temporary folder: it's uploaded as a GitHub release
#                        rather than committed, because VLCKit makes Binge ~90 MB
#
# Nothing is published until you run the command it prints at the end. That
# pushes the release commit, uploads the zip as a GitHub release, and only
# then pushes latest.json, so no copy of Binge sees an update it can't download.
#
# Errors print a BG-8xx code.
#
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
REPO="jonpikereally/Binge"

fail() {
  echo
  echo "Error $1: $2"
  echo "Look up this code on the Binge error list (or in Binge: Help → Binge Error List):"
  echo "  https://github.com/$REPO/blob/main/ERRORS.md"
  exit 1
}

# ---- Version -----------------------------------------------------------------
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
[[ "$BRANCH" == "main" ]] \
  || fail BG-812 "You're on '$BRANCH'. Releases go out from main: merge your work into main, then run git checkout main."
PROJECT=Binge.xcodeproj/project.pbxproj
if [[ $# -ge 1 ]]; then
  [[ "$1" =~ '^[0-9]+(\.[0-9]+)*$' ]] || { echo "Usage: ./scripts/release.sh [version, e.g. 1.1]"; exit 1; }
  sed -i '' "s/MARKETING_VERSION = [0-9.]*;/MARKETING_VERSION = $1;/" "$PROJECT"
fi
VERSION="$(grep -m1 -oE 'MARKETING_VERSION = [0-9.]+;' "$PROJECT" | grep -oE '[0-9.]+[0-9]')"
if [[ -f updates/latest.json ]]; then
  PUBLISHED="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' updates/latest.json 2>/dev/null)"
  [[ "$PUBLISHED" != "$VERSION" ]] \
    || fail BG-809 "updates/latest.json already announces v$VERSION. Run ./scripts/release.sh <new version>."
fi

NOTES="${UPDATE_NOTES:-}"
if [[ -z "$NOTES" && -f RELEASE_NOTES.txt ]]; then NOTES="$(<RELEASE_NOTES.txt)"; fi
[[ -n "$NOTES" ]] || fail BG-811 "No release notes. Write what's new in RELEASE_NOTES.txt (or pass UPDATE_NOTES=\"…\")."

# ---- Build --------------------------------------------------------------------
if [[ ! -d Packages/VLCKit/VLCKit.xcframework || ! -d Packages/VLCKit/MobileVLCKit.xcframework ]]; then
  ./scripts/fetch-vlckit.sh || exit 1
fi
WORK="${TMPDIR:-/tmp}/binge-release"
BUILD="$WORK/build"
LOG="$WORK/build.log"
mkdir -p "$WORK"
echo "Building Binge $VERSION (Release, Apple silicon). This takes a minute or two…"
if ! xcodebuild -project Binge.xcodeproj -scheme Binge -configuration Release \
       -destination 'platform=macOS,arch=arm64' -derivedDataPath "$BUILD" build > "$LOG" 2>&1; then
  grep -E 'error:' "$LOG" | sort -u | head -20
  fail BG-804 "xcodebuild failed. The whole log is in $LOG"
fi
BUILT="$BUILD/Build/Products/Release/Binge.app"
BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$BUILT/Contents/Info.plist")"
[[ "$BUILT_VERSION" == "$VERSION" ]] \
  || fail BG-810 "The build says v$BUILT_VERSION but the project says v$VERSION."

# ---- Public error list ----------------------------------------------------------
# Rebuilt from the app's own catalogue, then checked against every code the
# app and the scripts mention.
"$BUILT/Contents/MacOS/Binge" --print-error-list > ERRORS.md.tmp && mv ERRORS.md.tmp ERRORS.md \
  || fail BG-810 "Couldn't write ERRORS.md."
missing="$(grep -rohE 'BG-[0-9]{3}' Binge scripts | sort -u | while read -r code; do
  grep -q "^| $code |" ERRORS.md || echo "$code"
done)"
[[ -z "$missing" ]] || fail BG-808 "Missing from ERRORS.md: $(echo "$missing" | tr '\n' ' ')"

# ---- Package ----------------------------------------------------------------------
DIST="$WORK/dist"
rm -rf "$DIST"
mkdir -p "$DIST/Binge"
ditto --norsrc "$BUILT" "$DIST/Binge/Binge.app" || fail BG-810 "Couldn't copy the built app."

cat > "$DIST/Binge/Install Binge.command" <<'INSTALL'
#!/bin/bash
# Binge installer: copies Binge to ~/Applications and opens it.
cd "$(dirname "$0")"
fail() {
  echo
  echo "Error $1: $2"
  echo "Look up this code on the Binge error list:"
  echo "  https://github.com/jonpikereally/Binge/blob/main/ERRORS.md"
  echo "(You can also give that page to an AI assistant for help.)"
  exit 1
}
echo "Installing Binge…"
if pgrep -x Binge >/dev/null; then
  echo "Quitting Binge first…"
  pkill -x Binge
  for _ in $(seq 1 50); do pgrep -x Binge >/dev/null || break; sleep 0.2; done
fi
mkdir -p ~/Applications || fail BG-805 "Couldn't create ~/Applications."
rm -rf ~/Applications/Binge.app
ditto --norsrc Binge.app ~/Applications/Binge.app || fail BG-805 "Couldn't copy Binge into ~/Applications."
# Clear the download quarantine and re-sign here so macOS trusts it on this Mac.
xattr -dr com.apple.quarantine ~/Applications/Binge.app 2>/dev/null
codesign --force --sign - ~/Applications/Binge.app 2>/dev/null || fail BG-806 "Couldn't sign Binge for this Mac."
open ~/Applications/Binge.app || fail BG-807 "Binge was installed but didn't open. Open it yourself from ~/Applications."
echo
echo "Done! Binge is in ~/Applications. From now on, Binge → Check for Updates… keeps it current."
INSTALL
chmod +x "$DIST/Binge/Install Binge.command"

cat > "$DIST/Binge/README.txt" <<README
Binge v$VERSION: your own TV shows, Netflix-style, from your Mac or NAS
Apple silicon Macs, macOS 15 or newer
https://github.com/$REPO

INSTALL
Double-click "Install Binge.command".
If macOS blocks it: right-click it, choose Open, then Open again.

USE
• Settings → Library: add the folders your TV shows are in (on the Mac,
  a drive or a NAS). Binge finds the shows, seasons and episodes.
• Home shows Continue Watching and Next Up; Binge remembers where you
  stopped in every episode and plays the next one by itself.
• Settings → Artwork: add a free TMDB key for posters and episode stills.
  Without one, Binge uses frames from your videos.

UPDATES
Binge checks this project on GitHub for new versions. Binge → Check for
Updates… installs them; your library and progress are kept.

PRIVACY
No accounts, no analytics. Binge reads your video folders, asks TMDB for
artwork if you add a key, and fetches a small version file from GitHub.
Playback by VLCKit (LGPL), https://www.videolan.org/vlc/libvlc.html
README

ZIP="$WORK/Binge-$VERSION.zip"
rm -f "$ZIP"
(cd "$DIST" && ditto -c -k --norsrc --noextattr --noqtn --keepParent Binge "$ZIP") \
  || fail BG-810 "Couldn't zip the release."

# ---- Update feed (last, so it never points at something half-made) ---------------
URL="https://github.com/$REPO/releases/download/v$VERSION/Binge-$VERSION.zip"
mkdir -p updates
/usr/bin/python3 -c 'import json,sys; print(json.dumps({"version": sys.argv[1], "url": sys.argv[2], "notes": sys.argv[3]}, indent=2))' \
  "$VERSION" "$URL" "$NOTES" > updates/latest.json.tmp && mv -f updates/latest.json.tmp updates/latest.json \
  || fail BG-810 "Couldn't write updates/latest.json."
printf '%s\n' "$NOTES" > "$WORK/notes.txt"

SIZE="$(du -h "$ZIP" | cut -f1 | tr -d ' ')"
echo
echo "Binge $VERSION is ready ($SIZE zip): $ZIP"
echo "Publish it with this one command (commit, upload the zip as release v$VERSION, then push latest.json):"
echo
# The first commit is skipped when the release changed nothing but latest.json
# (git commit would fail on an empty commit and stop the chain).
echo "cd \"$ROOT\" && git add -A -- . ':(exclude)updates/latest.json' && { git diff --cached --quiet || git commit -m \"Binge $VERSION\"; } && git push origin main && gh release create v$VERSION \"$ZIP\" --repo $REPO --target main --title \"Binge $VERSION\" --notes-file \"$WORK/notes.txt\" && git add updates/latest.json && git commit -m \"Publish the Binge $VERSION update\" && git push origin main"

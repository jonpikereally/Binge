#!/bin/zsh
#
# install.sh — builds Binge (Release, Apple silicon) and installs it in
# ~/Applications, then opens it. Run it from Terminal whenever you want the
# latest code as your everyday copy:
#
#   ./scripts/install.sh
#
# The build happens in a temporary folder, outside Dropbox. If Binge is open
# it's quit first (anything playing stops; your place is kept as of the last
# few seconds). Errors print a BG-8xx code.
#
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

fail() {
  echo
  echo "Error $1: $2"
  echo "Look up this code on the Binge error list (or in Binge: Help → Binge Error List):"
  echo "  https://github.com/jonpikereally/Binge/blob/main/ERRORS.md"
  exit 1
}

# VLCKit isn't in git; fetch it the first time.
if [[ ! -d Packages/VLCKit/VLCKit.xcframework || ! -d Packages/VLCKit/MobileVLCKit.xcframework ]]; then
  ./scripts/fetch-vlckit.sh || exit 1
fi

BUILD="${TMPDIR:-/tmp}/binge-install-build"
LOG="$BUILD.log"
echo "Building Binge (Release, Apple silicon). This takes a minute or two…"
if ! xcodebuild -project Binge.xcodeproj -scheme Binge -configuration Release \
       -destination 'platform=macOS,arch=arm64' -derivedDataPath "$BUILD" build > "$LOG" 2>&1; then
  grep -E 'error:' "$LOG" | sort -u | head -20
  fail BG-804 "xcodebuild failed. The whole log is in $LOG"
fi
BUILT="$BUILD/Build/Products/Release/Binge.app"
APP="$HOME/Applications/Binge.app"

if pgrep -x Binge >/dev/null; then
  echo "Quitting Binge…"
  pkill -x Binge
  for _ in {1..50}; do pgrep -x Binge >/dev/null || break; sleep 0.2; done
fi

mkdir -p "$HOME/Applications" || fail BG-805 "Couldn't create ~/Applications."
rm -rf "$APP"
ditto --norsrc "$BUILT" "$APP" || fail BG-805 "Couldn't copy Binge into ~/Applications."
xattr -cr "$APP"
codesign --force --sign - "$APP" || fail BG-806 "Couldn't sign Binge for this Mac."

# Point Finder, Spotlight and "Open With" at the installed copy, not the build.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$BUILT" >/dev/null 2>&1 || true
"$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true

open "$APP" || fail BG-807 "Binge was installed but didn't open. Open it yourself from ~/Applications."
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null)"
echo
echo "Installed Binge $VERSION in ~/Applications."
echo "macOS may ask once more for your TMDB key (click Always Allow) and for your NAS or drives (click Allow)."

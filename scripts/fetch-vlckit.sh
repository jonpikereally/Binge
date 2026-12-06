#!/bin/bash
#
# fetch-vlckit.sh — downloads VLCKit (VideoLAN's official macOS build), verifies it,
# and puts VLCKit.xcframework into Packages/VLCKit/ where the Xcode project expects it.
#
# Run it once after cloning, and again whenever VLCKIT_VERSION below changes.
# Safe to re-run: it does nothing if the right version is already in place.
#
# Errors print a BG-8xx code; the Error List (Help → Binge Error List) explains each.
#
set -euo pipefail

# ---- What to download -------------------------------------------------------
# Newest macOS VLCKit 3 release as of 2026-12-06 (3.7.5 was iOS-only).
# The URL and checksum come from VLCKit's own podspec for the 3.7.4 tag.
VLCKIT_VERSION="3.7.4"
VLCKIT_URL="https://download.videolan.org/pub/cocoapods/prod/VLCKit-3.0-20260922-1444.tar.xz"
VLCKIT_SHA256="d57a80455900e031ec87b08bdc684ba58989f9cec317b04739b2ee6b1d7a1868"
# -----------------------------------------------------------------------------

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Packages/VLCKit"
FRAMEWORK="$DEST/VLCKit.xcframework"
STAMP="$DEST/.vlckit-version"

fail() {
    # $1 = error code, $2 = message
    echo "" >&2
    echo "Error $1: $2" >&2
    echo "See Help → Binge Error List in the app (or Binge/Errors/ErrorCatalog.swift) for how to fix it." >&2
    exit 1
}

if [[ -d "$FRAMEWORK" && -f "$STAMP" && "$(cat "$STAMP")" == "$VLCKIT_VERSION" ]]; then
    echo "VLCKit $VLCKIT_VERSION is already in place. Nothing to do."
    exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/binge-vlckit.XXXXXX")" \
    || fail "BG-803" "Couldn't create a temporary folder to unpack VLCKit in."
trap 'rm -rf "$WORK"' EXIT

echo "Downloading VLCKit $VLCKIT_VERSION from VideoLAN (about 95 MB)…"
curl -fL --progress-bar -o "$WORK/vlckit.tar.xz" "$VLCKIT_URL" \
    || fail "BG-801" "Couldn't download VLCKit from $VLCKIT_URL"

echo "Checking the download's checksum…"
ACTUAL="$(shasum -a 256 "$WORK/vlckit.tar.xz" | awk '{print $1}')"
[[ "$ACTUAL" == "$VLCKIT_SHA256" ]] \
    || fail "BG-802" "Checksum mismatch: expected $VLCKIT_SHA256, got $ACTUAL. The download was discarded."

echo "Unpacking…"
tar -xJf "$WORK/vlckit.tar.xz" -C "$WORK" \
    || fail "BG-803" "Couldn't unpack the VLCKit archive."
SOURCE="$WORK/VLCKit - binary package/VLCKit.xcframework"
[[ -d "$SOURCE" ]] || fail "BG-803" "The archive doesn't contain VLCKit.xcframework where expected."

rm -rf "$FRAMEWORK"
mkdir -p "$FRAMEWORK"
# Keep the 200+ MB framework out of Dropbox sync (it's re-downloadable, and it's in .gitignore).
xattr -w com.dropbox.ignored 1 "$FRAMEWORK" 2>/dev/null || true
ditto "$SOURCE" "$FRAMEWORK" \
    || fail "BG-803" "Couldn't copy VLCKit.xcframework into $DEST"
cp "$WORK/VLCKit - binary package/COPYING.txt" "$DEST/VLCKit-LICENSE.txt" 2>/dev/null || true
echo "$VLCKIT_VERSION" > "$STAMP"

echo "Done: VLCKit $VLCKIT_VERSION is in Packages/VLCKit/VLCKit.xcframework"

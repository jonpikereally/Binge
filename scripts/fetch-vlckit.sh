#!/bin/bash
#
# fetch-vlckit.sh — downloads VideoLAN's official VLCKit builds, verifies them,
# and puts them into Packages/VLCKit/ where the Xcode project expects them:
#
#   VLCKit.xcframework        macOS, for the Mac app        (~95 MB download)
#   MobileVLCKit.xcframework  iOS, for the iPad app         (~220 MB download, 1 GB unpacked)
#
# Both are needed to build either app, because Xcode loads the whole package.
# Run it once after cloning, and again whenever a version below changes.
# Safe to re-run: it skips whatever is already in place.
#
# Errors print a BG-8xx code; the Error List (Help → Binge Error List) explains each.
#
set -euo pipefail

# ---- What to download -------------------------------------------------------
# The URLs and checksums come from VideoLAN's own podspecs for these tags.
# Mac: newest macOS VLCKit 3 release as of 2026-12-06 (3.7.5 was iOS-only).
VLCKIT_VERSION="3.7.4"
VLCKIT_URL="https://download.videolan.org/pub/cocoapods/prod/VLCKit-3.0-20260922-1444.tar.xz"
VLCKIT_SHA256="d57a80455900e031ec87b08bdc684ba58989f9cec317b04739b2ee6b1d7a1868"
# iPad: newest MobileVLCKit 3 release as of 2026-12-07.
MOBILEVLCKIT_VERSION="3.7.5"
MOBILEVLCKIT_URL="https://download.videolan.org/pub/cocoapods/prod/MobileVLCKit-3.7.5-a213fd11-6de05adc.tar.xz"
MOBILEVLCKIT_SHA256="a76f7a6cfcde4209b56f943e6e18400659d8a7a93ff482f8b1d059468d11e6be"
# -----------------------------------------------------------------------------

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Packages/VLCKit"

fail() {
    # $1 = error code, $2 = message
    echo "" >&2
    echo "Error $1: $2" >&2
    echo "Look up this code on the Binge error list (or in Binge: Help → Binge Error List):" >&2
    echo "  https://github.com/jonpikereally/Binge/blob/main/ERRORS.md" >&2
    exit 1
}

# fetch <name> <version> <url> <sha256> <folder inside the archive> <stamp file> <size note>
fetch() {
    local name="$1" version="$2" url="$3" sha="$4" inner="$5" stamp="$DEST/$6" size="$7"
    local framework="$DEST/$name.xcframework"

    if [[ -d "$framework" && -f "$stamp" && "$(cat "$stamp")" == "$version" ]]; then
        echo "$name $version is already in place."
        return 0
    fi

    local work
    work="$(mktemp -d "${TMPDIR:-/tmp}/binge-vlckit.XXXXXX")" \
        || fail "BG-803" "Couldn't create a temporary folder to unpack $name in."
    # shellcheck disable=SC2064
    trap "rm -rf '$work'" EXIT

    echo "Downloading $name $version from VideoLAN ($size)…"
    curl -fL --progress-bar -o "$work/archive.tar.xz" "$url" \
        || fail "BG-801" "Couldn't download $name from $url"

    echo "Checking the download's checksum…"
    local actual
    actual="$(shasum -a 256 "$work/archive.tar.xz" | awk '{print $1}')"
    [[ "$actual" == "$sha" ]] \
        || fail "BG-802" "$name checksum mismatch: expected $sha, got $actual. The download was discarded."

    echo "Unpacking…"
    tar -xJf "$work/archive.tar.xz" -C "$work" \
        || fail "BG-803" "Couldn't unpack the $name archive."
    local source="$work/$inner/$name.xcframework"
    [[ -d "$source" ]] || fail "BG-803" "The archive doesn't contain $name.xcframework where expected."

    rm -rf "$framework"
    mkdir -p "$framework"
    # Keep the framework out of Dropbox sync (it's re-downloadable, and it's in .gitignore).
    xattr -w com.dropbox.ignored 1 "$framework" 2>/dev/null || true
    ditto "$source" "$framework" \
        || fail "BG-803" "Couldn't copy $name.xcframework into $DEST"
    cp "$work/$inner/COPYING.txt" "$DEST/VLCKit-LICENSE.txt" 2>/dev/null || true
    echo "$version" > "$stamp"
    rm -rf "$work"
    trap - EXIT
    echo "Done: $name $version is in Packages/VLCKit/$name.xcframework"
}

fetch VLCKit "$VLCKIT_VERSION" "$VLCKIT_URL" "$VLCKIT_SHA256" \
    "VLCKit - binary package" .vlckit-version "about 95 MB"
fetch MobileVLCKit "$MOBILEVLCKIT_VERSION" "$MOBILEVLCKIT_URL" "$MOBILEVLCKIT_SHA256" \
    "MobileVLCKit-binary" .mobilevlckit-version "about 220 MB"

#!/bin/bash
set -euo pipefail

if [[ $# != 1 ]]; then
    echo "Usage: $0 OUTPUT_DIRECTORY" >&2
    exit 2
fi
repo=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)
app="$out/Frameflow.app"
stage=$(mktemp -d "$out/.release.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

if [[ $(uname -m) != arm64 || -e "$app" ]]; then
    echo "Use an arm64 Mac and an output directory without Frameflow.app." >&2
    exit 1
fi
brew_prefix=${FRAMEFLOW_BREW_PREFIX:-/opt/homebrew}
export FRAMEFLOW_LIBRARY_ROOTS=${FRAMEFLOW_LIBRARY_ROOTS:-$brew_prefix}
identity=${FRAMEFLOW_SIGN_IDENTITY:--}
sign=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    [[ "$identity" = "Developer ID Application: "* ]] || {
        echo "FRAMEFLOW_SIGN_IDENTITY must be a Developer ID Application identity." >&2
        exit 1
    }
    sign+=(--options runtime --timestamp)
fi

xcodebuild -project "$repo/Frameflow.xcodeproj" -scheme Frameflow -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$out/.xcode" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO CLANG_ENABLE_STAT_CACHE=NO \
    "MPV_PREFIX=${MPV_PREFIX:-$brew_prefix/opt/mpv}" \
    "FFMPEG_PREFIX=${FFMPEG_PREFIX:-$brew_prefix/opt/ffmpeg}" build

bundle="$stage/Frameflow.app"
ditto "$out/.xcode/Build/Products/Release/Frameflow.app" "$bundle"
"$repo/scripts/bundle-dependencies.sh" "$bundle"
for dylib in "$bundle"/Contents/Frameworks/*.dylib; do
    codesign "${sign[@]}" "$dylib"
done
codesign "${sign[@]}" --entitlements "$repo/Frameflow/Frameflow.entitlements" "$bundle"
codesign --verify --deep --strict "$bundle"
mv "$bundle" "$app"

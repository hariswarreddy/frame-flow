#!/bin/bash
set -euo pipefail

if [[ $# != 1 ]]; then
    echo "Usage: $0 OUTPUT_DIRECTORY" >&2
    exit 2
fi
out=$(cd "$1" && pwd)
app="$out/Frameflow.app"
info="$app/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$info")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
image="Frameflow-$version-arm64.dmg"
[[ ! -e "$out/$image" && ! -e "$out/$image.sha256" ]] || {
    echo "Use an output directory without an existing release image or checksum." >&2
    exit 1
}

identity=${FRAMEFLOW_SIGN_IDENTITY:--}
notary=()
if [[ -n ${FRAMEFLOW_NOTARY_PROFILE:-} ]]; then
    notary=(--keychain-profile "$FRAMEFLOW_NOTARY_PROFILE")
elif [[ -n ${FRAMEFLOW_NOTARY_KEY:-}${FRAMEFLOW_NOTARY_KEY_ID:-}${FRAMEFLOW_NOTARY_ISSUER:-} ]]; then
    notary=(--key "${FRAMEFLOW_NOTARY_KEY:?}" --key-id "${FRAMEFLOW_NOTARY_KEY_ID:?}" --issuer "${FRAMEFLOW_NOTARY_ISSUER:?}")
fi
if [[ "$identity" == "-" && ${#notary[@]} -gt 0 ]]; then
    echo "Notarization requires a Developer ID Application signature." >&2
    exit 1
fi
if [[ "$identity" != "-" ]]; then
    authority=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -n 1)
    [[ "$authority" == "$identity" ]] || {
        echo "The app must already be signed with FRAMEFLOW_SIGN_IDENTITY." >&2
        exit 1
    }
fi

stage=$(mktemp -d "$out/.dmg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto "$app" "$stage/volume/Frameflow.app"
ln -s /Applications "$stage/volume/Applications"
cp "$app/Contents/Resources/Frameflow.icns" "$stage/volume/.VolumeIcon.icns"
xcrun SetFile -a C "$stage/volume"
hdiutil create -srcfolder "$stage/volume" -volname Frameflow -fs HFS+ -format UDZO -ov "$stage/$image"

if [[ "$identity" != "-" ]]; then
    codesign --sign "$identity" --timestamp "$stage/$image"
    codesign --verify --strict "$stage/$image"
fi
if [[ ${#notary[@]} -gt 0 ]]; then
    xcrun notarytool submit "$stage/$image" "${notary[@]}" --wait
    xcrun stapler staple "$stage/$image"
    xcrun stapler validate "$stage/$image"
fi
(cd "$stage" && shasum -a 256 "$image" > "$image.sha256")
mv "$stage/$image" "$stage/$image.sha256" "$out/"
cat "$out/$image.sha256"

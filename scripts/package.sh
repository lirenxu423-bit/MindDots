#!/bin/bash
# Build the DMG and signed update metadata locally. Never export the signing key.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/MindMyFiles.app
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
account=$(plutil -extract CFBundleIdentifier raw "$plist")
repo="https://github.com/lirenxu423-bit/MindMyFiles"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]]
[[ $(plutil -extract SUFeedURL raw "$plist") == "$repo/releases/latest/download/appcast.xml" ]]
[[ $(plutil -extract SUPublicEDKey raw "$plist") == "$(build/sparkle/bin/generate_keys --account "$account" -p)" ]] || {
    echo "Local signing key unavailable or wrong public key." >&2
    exit 1
}
codesign --verify --strict --deep "$app"
out=build/dist
stage=$(mktemp -d "$PWD/build/package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/disk" "$stage/feed"
ditto "$app" "$stage/disk/MindMyFiles.app"
ln -s /Applications "$stage/disk/Applications"
name=MindMyFiles-$version-arm64
hdiutil create -quiet -fs HFS+ -volname MindMyFiles -srcfolder "$stage/disk" -format UDZO "$stage/$name.dmg"
hdiutil verify -quiet "$stage/$name.dmg"
ditto -c -k --norsrc --keepParent "$app" "$stage/feed/$name.zip"
build/sparkle/bin/generate_appcast --account "$account" --maximum-deltas 0 \
    --download-url-prefix "$repo/releases/download/v$version/" "$stage/feed"
swift scripts/verify-update.swift "$app" "$stage/feed"
grep -Fq "<sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>" "$stage/feed/appcast.xml"
grep -Fq "$repo/releases/download/v$version/$name.zip" "$stage/feed/appcast.xml"
mkdir -p "$out"
mv "$stage/$name.dmg" "$stage/feed/$name.zip" "$stage/feed/appcast.xml" "$out/"
(cd "$out"; shasum -a 256 "$name.dmg" "$name.zip" appcast.xml > SHA256SUMS.txt)
echo "Prepared $name in $out. Verify Developer ID and notarization status before publishing."

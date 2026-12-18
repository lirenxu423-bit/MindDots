#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-build}
src=(Sources/*.swift)
name=MindDots
case "$mode" in
    build) ;;
    release) bash scripts/sparkle.sh ;;
    test) name=MindDotsTests; src+=(-D TEST_BUILD Tests/*.swift) ;;
    *) echo "Usage: bash build.sh [build|test|release]" >&2; exit 64 ;;
esac
app="$PWD/build/$name.app"
mac="$app/Contents/MacOS"
rm -rf "$app"
mkdir -p "$mac" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
if [[ $mode == test ]]; then
    plutil -replace CFBundleIdentifier -string app.mindmyfiles.mac.tests "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string MindDotsTests "$app/Contents/Info.plist"
fi
cp Resources/MindMyFiles.icns "$app/Contents/Resources/MindDots.icns"
cp Resources/discover.js "$app/Contents/Resources/"
if [[ $mode == release ]]; then
    framework="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$app/Contents/Frameworks"
    ditto build/sparkle/Sparkle.framework "$framework"
    cp build/sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE"
    cp LICENSE "$app/Contents/Resources/LICENSE"
    plutil -insert SUFeedURL -string 'https://github.com/lirenxu423-bit/MindDots/releases/latest/download/appcast.xml' "$app/Contents/Info.plist"
    plutil -insert SUPublicEDKey -string 'FldT3xgah/fQvhcGWeo0OnXYbUyIr35G/v8H7N7f3qM=' "$app/Contents/Info.plist"
    for key in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction SUEnableAutomaticChecks; do
        plutil -insert "$key" -bool YES "$app/Contents/Info.plist"
    done
    plutil -insert SUAutomaticallyUpdate -bool NO "$app/Contents/Info.plist"
    plutil -insert SUScheduledCheckInterval -integer 86400 "$app/Contents/Info.plist"
    src+=(-D DISTRIBUTION -F "$app/Contents/Frameworks" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
fi
swiftc -swift-version 5 -j 6 -larchive -target arm64-apple-macosx26.0 "${src[@]}" -o "$mac/MindDots"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
echo "$app"
if [[ $mode == test ]]; then
    for suite in --extra-tests --sources-test --live-test --sample-test; do
        log="build/$suite.log"
        "$mac/MindDots" --verify-map "$suite" | tee "$log"
        if grep -q '^FAIL' "$log" || ! grep -q '^PASS' "$log"; then exit 1; fi
    done
fi

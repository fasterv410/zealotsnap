#!/bin/sh
# Builds and signs "build/Zealot Snap.app".
set -eu
cd "$(dirname "$0")/.."

identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
[ -n "$identity" ] || { echo "No Apple Development certificate found. Screen Recording permission would reset on every build." >&2; exit 1; }

swift build -c release --product ZealotSnap
app="build/Zealot Snap.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/ZealotSnap" "$app/Contents/MacOS/"
cp App/Info.plist "$app/Contents/"
cp App/AppIcon.icns "$app/Contents/Resources/"
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"

#!/bin/sh
# Builds "build/Zealot-Snap-<version>.dmg" for other people, for Apple silicon and Intel.
# Signed ad hoc: an Apple Development certificate would publish its owner's name and other Macs would reject it anyway.
# With a Developer ID certificate, sign with that and notarize instead.
set -eu
cd "$(dirname "$0")/.."

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" App/Info.plist)
staging=build/dmg
app="$staging/Zealot Snap.app"
dmg="build/Zealot-Snap-$version.dmg"

swift build -c release --product ZealotSnap --arch arm64 --arch x86_64
rm -rf "$staging" "$dmg"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/ZealotSnap" "$app/Contents/MacOS/"
strip -S "$app/Contents/MacOS/ZealotSnap"
cp App/Info.plist LICENSE "$app/Contents/Resources/"
mv "$app/Contents/Resources/Info.plist" "$app/Contents/"
cp App/AppIcon.icns "$app/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD -- Sources App Package.swift)" "$app/Contents/Info.plist"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname "Zealot Snap" -srcfolder "$staging" -format UDZO "$dmg"
rm -rf "$staging"
shasum -a 256 "$dmg"

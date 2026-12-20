#!/bin/sh
# Builds "build/Zealot-Snap-<version>.dmg" for other people, for Apple silicon and Intel.
# Signed with the self-signed certificate "Zealot Snap" from the Keychain, which keeps its owner's name out of the app.
# macOS ties the Screen Recording permission to that certificate, so always use the same one: a new one makes everybody
# allow the app again. With a Developer ID certificate, sign with that and notarize instead.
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
codesign --force --options runtime --timestamp=none --sign "Zealot Snap" "$app"
codesign --verify --strict "$app"
ln -s /Applications "$staging/Applications"
cp "App/If macOS blocks the app.txt" "$staging/"
hdiutil create -quiet -volname "Zealot Snap" -srcfolder "$staging" -format UDZO "$dmg"
rm -rf "$staging"
shasum -a 256 "$dmg"
